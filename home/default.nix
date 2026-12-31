{
  pkgs,
  ...
}:

{
  imports = [
    ./noctalia.nix
    ./niri.nix
  ];

  home = {
    username = "dtoma";
    homeDirectory = "/home/dtoma";
    stateVersion = "26.05";

    shellAliases = {
      em = "emacsclient -nw";
      rebuild = "nh os switch";
      rebuild-test = "nh os test";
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

    emacs = {
      enable = true;
      extraPackages = epkgs: [
        epkgs.nix-mode
        epkgs.nixfmt
        epkgs.expand-region
      ];
      extraConfig = ''
        (setq standard-indent 2)
      '';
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

    home-manager.enable = true;
  };

  services.emacs = {
    enable = true;
    defaultEditor = true;
  };

  systemd.user.startServices = "sd-switch";
}
