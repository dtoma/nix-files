{
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    ./appvms.nix
    inputs.microvm.nixosModules.host
  ];

  # Hardware security keys (YubiKey FIDO2 sk-ssh-ed25519 / WebAuthn Passkeys).
  services.pcscd.enable = true;
  services.udev.packages = [ pkgs.yubikey-personalization ];

  environment.systemPackages = with pkgs; [
    libfido2
    yubikey-manager
  ];
}
