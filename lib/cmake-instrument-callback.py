#!/usr/bin/env python3
"""CMake 4.1+ build instrumentation callback.

Triggered automatically by CMake user-level instrumentation hooks (postCMakeBuild,
postInstall, postTest). Because CMake deletes raw index & snippet files once all
callbacks exit, this script:
  1. Archives the index + snippets into <buildDir>/instrumentation/<indexName>/
  2. Converts timing snippets into Chrome/Perfetto Trace Event Format (trace.json)
     with multi-lane parallel packing (open in https://ui.perfetto.dev/ or about://tracing)
  3. Writes a human-readable summary to <buildDir>/instrumentation/latest-summary.txt
  4. Best-effort emits a structured OTLP/HTTP JSON log record to the local
     OpenTelemetry Collector (127.0.0.1:4318/v1/logs) for Grafana/Loki history
     (silently skipped with a 200ms timeout if OTel is stopped).
"""

from __future__ import annotations

import json
import os
import shutil
import socket
import sys
import time
import urllib.request
from collections import defaultdict
from pathlib import Path
from typing import Any


def snippet_label(s: dict[str, Any]) -> str:
    role = s.get("role", "unknown")
    if role == "compile":
        src = s.get("source") or (s.get("outputs") or [""])[0]
        target = s.get("target", "")
        short_src = Path(src).name if src else "compile"
        return f"{short_src} [{target}]" if target else short_src
    if role == "link":
        return f"link {s.get('target') or (s.get('outputs') or [''])[0]}"
    if role == "test":
        return f"test {s.get('testName', 'unnamed')}"
    if role == "custom":
        outs = s.get("outputs") or []
        return f"custom {Path(outs[0]).name}" if outs else "custom"
    return role


def build_perfetto_trace(snippets: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Pack overlapping snippets into parallel lanes in Chrome Trace Event Format."""
    ordered = sorted(snippets, key=lambda s: (s.get("timeStart", 0), -s.get("duration", 0)))
    lane_ends: list[int] = []
    events: list[dict[str, Any]] = []

    for s in ordered:
        start_ms = int(s.get("timeStart", 0))
        dur_ms = max(int(s.get("duration", 0)), 1)
        end_ms = start_ms + dur_ms

        tid = -1
        for i, lane_end in enumerate(lane_ends):
            if lane_end <= start_ms:
                tid = i + 1
                lane_ends[i] = end_ms
                break
        if tid == -1:
            lane_ends.append(end_ms)
            tid = len(lane_ends)

        args: dict[str, Any] = {
            "role": s.get("role", "unknown"),
            "result": s.get("result", 0),
        }
        for key in (
            "target",
            "targetType",
            "source",
            "language",
            "testName",
            "config",
            "outputs",
            "outputSizes",
            "command",
            "dynamicSystemInformation",
        ):
            if key in s:
                args[key] = s[key]

        events.append(
            {
                "name": snippet_label(s),
                "cat": s.get("role", "cmake"),
                "ph": "X",
                "ts": start_ms * 1000,
                "dur": dur_ms * 1000,
                "pid": 1,
                "tid": tid,
                "args": args,
            }
        )

    # Also emit host memory counter samples when dynamicSystemInformation is present.
    mem_samples: list[tuple[int, float]] = []
    for s in ordered:
        dyn = s.get("dynamicSystemInformation")
        if isinstance(dyn, dict):
            t0 = int(s.get("timeStart", 0))
            dur = int(s.get("duration", 0))
            if "beforeHostMemoryUsed" in dyn:
                mem_samples.append((t0 * 1000, float(dyn["beforeHostMemoryUsed"]) / 1024.0))
            if "afterHostMemoryUsed" in dyn:
                mem_samples.append(((t0 + dur) * 1000, float(dyn["afterHostMemoryUsed"]) / 1024.0))

    for ts_us, mem_mib in sorted(mem_samples, key=lambda item: item[0]):
        events.append(
            {
                "name": "HostMemoryUsedMiB",
                "cat": "system",
                "ph": "C",
                "ts": ts_us,
                "pid": 1,
                "args": {"MiB": round(mem_mib, 1)},
            }
        )

    return events


def format_summary(
    index: dict[str, Any],
    snippets: list[dict[str, Any]],
    trace_path: Path,
) -> tuple[str, dict[str, Any]]:
    hook = index.get("hook", "manual")
    build_dir = index.get("buildDir", "")

    by_role_count: dict[str, int] = defaultdict(int)
    by_role_ms: dict[str, int] = defaultdict(int)
    failures: list[dict[str, Any]] = []
    peak_mem_kib = 0.0

    for s in snippets:
        role = s.get("role", "unknown")
        dur = int(s.get("duration", 0))
        by_role_count[role] += 1
        by_role_ms[role] += dur
        if int(s.get("result", 0)) != 0:
            failures.append(s)
        dyn = s.get("dynamicSystemInformation")
        if isinstance(dyn, dict):
            for k in ("beforeHostMemoryUsed", "afterHostMemoryUsed"):
                val = float(dyn.get(k, 0.0) or 0.0)
                if val > peak_mem_kib:
                    peak_mem_kib = val

    # Compute wall-clock span across all snippets.
    if snippets:
        min_start = min(int(s.get("timeStart", 0)) for s in snippets)
        max_end = max(int(s.get("timeStart", 0)) + int(s.get("duration", 0)) for s in snippets)
        wall_ms = max(0, max_end - min_start)
    else:
        wall_ms = 0

    lines = [
        f"CMake Instrumentation Summary (hook={hook})",
        f"  Build dir : {build_dir}",
        f"  Snippets  : {len(snippets)} | Failures: {len(failures)} | Wall time: {wall_ms} ms",
    ]
    if peak_mem_kib > 0:
        lines.append(f"  Peak RAM  : {peak_mem_kib / 1024.0:.1f} MiB host used")
    lines.append(f"  Trace JSON: {trace_path}  (open in https://ui.perfetto.dev/)")
    lines.append("")
    lines.append("By Role:")
    for role in sorted(by_role_count):
        lines.append(f"  - {role:<14} {by_role_count[role]:>4} steps   {by_role_ms[role]:>8} ms cumulative")

    interesting = [s for s in snippets if s.get("role") in ("compile", "link", "test", "custom", "configure")]
    slowest = sorted(interesting, key=lambda s: int(s.get("duration", 0)), reverse=True)[:10]
    if slowest:
        lines.append("")
        lines.append("Top Slowest Steps:")
        for s in slowest:
            status = "OK" if int(s.get("result", 0)) == 0 else f"EXIT={s.get('result')}"
            lines.append(f"  - {int(s.get('duration', 0)):>7} ms  [{status:<7}]  {snippet_label(s)}")

    if failures:
        lines.append("")
        lines.append("Failed Steps:")
        for s in failures:
            lines.append(f"  - EXIT={s.get('result')}  {snippet_label(s)}")

    meta = {
        "hook": hook,
        "build_dir": build_dir,
        "snippets": len(snippets),
        "failures": len(failures),
        "wall_ms": wall_ms,
        "peak_mem_mib": round(peak_mem_kib / 1024.0, 1),
    }
    return "\n".join(lines) + "\n", meta


def emit_otlp_log(summary_text: str, meta: dict[str, Any]) -> None:
    """Best-effort send build/test telemetry to local OTel Collector (127.0.0.1:4318)."""
    if os.environ.get("CMAKE_INSTRUMENT_OTEL", "1") == "0":
        return

    now_ns = str(time.time_ns())
    payload = {
        "resourceLogs": [
            {
                "resource": {
                    "attributes": [
                        {"key": "service.name", "value": {"stringValue": "cmake-instrumentation"}},
                        {"key": "host.name", "value": {"stringValue": socket.gethostname()}},
                    ]
                },
                "scopeLogs": [
                    {
                        "scope": {"name": "cmake-instrument-callback"},
                        "logRecords": [
                            {
                                "timeUnixNano": now_ns,
                                "severityNumber": 17 if meta["failures"] > 0 else 9,
                                "severityText": "ERROR" if meta["failures"] > 0 else "INFO",
                                "body": {"stringValue": summary_text.strip()},
                                "attributes": [
                                    {"key": "cmake.hook", "value": {"stringValue": str(meta["hook"])}},
                                    {"key": "cmake.build_dir", "value": {"stringValue": str(meta["build_dir"])}},
                                    {"key": "cmake.snippets", "value": {"intValue": str(meta["snippets"])}},
                                    {"key": "cmake.failures", "value": {"intValue": str(meta["failures"])}},
                                    {"key": "cmake.wall_ms", "value": {"intValue": str(meta["wall_ms"])}},
                                ],
                            }
                        ],
                    }
                ],
            }
        ]
    }
    req = urllib.request.Request(
        "http://127.0.0.1:4318/v1/logs",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=0.2):
            pass
    except Exception:
        # Local OTel Collector may be stopped (`obs stop`); never block or fail builds.
        pass


def main() -> int:
    if len(sys.argv) < 2:
        return 0

    index_path = Path(sys.argv[1])
    if not index_path.is_file():
        return 0

    with index_path.open("r", encoding="utf-8") as f:
        index = json.load(f)

    build_dir = Path(index["buildDir"])
    data_dir = Path(index["dataDir"])
    index_name = index_path.stem

    out_root = build_dir / "instrumentation"
    index_dir = out_root / index_name
    index_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(index_path, index_dir / index_path.name)

    snippets: list[dict[str, Any]] = []
    for rel in index.get("snippets", []):
        src = data_dir / rel
        if src.is_file():
            dst = index_dir / Path(rel).name
            shutil.copy2(src, dst)
            try:
                with src.open("r", encoding="utf-8") as sf:
                    snippets.append(json.load(sf))
            except Exception:
                pass

    trace_events = build_perfetto_trace(snippets)
    trace_path = index_dir / "trace.json"
    latest_trace = out_root / "latest-trace.json"
    trace_blob = json.dumps(trace_events)
    trace_path.write_text(trace_blob, encoding="utf-8")
    latest_trace.write_text(trace_blob, encoding="utf-8")

    summary_text, meta = format_summary(index, snippets, trace_path)
    (index_dir / "summary.txt").write_text(summary_text, encoding="utf-8")
    (out_root / "latest-summary.txt").write_text(summary_text, encoding="utf-8")

    emit_otlp_log(summary_text, meta)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        # Never break a user's CMake build due to telemetry callback errors.
        raise SystemExit(0)
