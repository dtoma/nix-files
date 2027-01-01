from app.main import greet


def test_greet() -> None:
    assert greet("Python") == "Hello, Python!"
