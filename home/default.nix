{
  pkgs,
  ...
}:

{
  imports = [
    ./dev.nix
    ./emacs.nix
    ./noctalia.nix
    ./niri.nix
  ];

  home = {
    username = "dtoma";
    homeDirectory = "/home/dtoma";
    stateVersion = "26.05";

    shellAliases = {
      em = "emacsclient -nw -a ''";
      emc = "emacsclient -c -n -a ''";
      rebuild = "nh os switch";
      rebuild-test = "nh os test";
      # Run in /tmp so ./result and <host>.qcow2 never dirty ~/nix-files.
      rebuild-vm = "(cd /tmp && nixos-rebuild build-vm --flake /etc/nixos#$(hostname) && ./result/bin/run-$(hostname)-vm)";
      dev-cpp = "nix develop /etc/nixos#cpp --offline";
      dev-py = "nix develop /etc/nixos#python --offline";
      dev-rs = "nix develop /etc/nixos#rust --offline";
      dev-hs = "nix develop /etc/nixos#haskell --offline";
    };

    packages = with pkgs; [
      # Monitoring & performance
      btop
      iotop
      iftop

      # Syscall & debugging tools
      strace
      ltrace
      lsof

      # Hardware & system inspection
      sysstat
      lm_sensors
      ethtool
      pciutils
      usbutils
    ];
  };

  programs = {
    bash = {
      enable = true;
      enableCompletion = true;
    };

    direnv = {
      enable = true;
      enableBashIntegration = true;
      nix-direnv.enable = true;
    };

    ghostty = {
      enable = true;
      package = if pkgs.stdenv.isDarwin then pkgs.ghostty-bin else pkgs.ghostty;
      enableBashIntegration = true;
      settings = {
        theme = "Abernathy";
        background-opacity = "0.95";
        font-family = "FiraCode Nerd Font";
      };
    };

    git = {
      enable = true;
      settings = {
        # Stop Git HTTPS prompts from falling back to NixOS's $SSH_ASKPASS (ksshaskpass),
        # while leaving ksshaskpass untouched for real SSH keys.
        core.askPass = "";
        # Automatically use SSH for your own GitHub repos (public & private) while keeping
        # third-party public GitHub repos on plain HTTPS.
        url."git@github.com:dtoma/".insteadOf = "https://github.com/dtoma/";
      };
    };

    gh = {
      enable = true;
      settings.git_protocol = "ssh";
    };

    home-manager.enable = true;
  };

  systemd.user.startServices = "sd-switch";
}
