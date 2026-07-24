{
  lib,
  modulesPath,
  pkgs,
  ...
}:
let
  configurationTemplate = ./configuration.nix;
in
{
  imports = [ "${modulesPath}/virtualisation/docker-image.nix" ];

  system.stateVersion = "26.05";
  networking.hostName = "nixos-exedev";

  # The stock Docker profile's cloned configuration omits external modules.
  # Embed this source as a template, then create a regular editable file once.
  installer.cloneConfig = false;
  environment.etc."nixos-template/configuration.nix".source = configurationTemplate;
  # The Docker profile writes /run/systemd/container in this command list.
  # Create its parent first because activation mounts a fresh tmpfs on /run.
  boot.postBootCommands = lib.mkBefore ''
    ${pkgs.coreutils}/bin/install -d -m 0755 /run/systemd
    ${pkgs.coreutils}/bin/install -d -m 0755 /etc/nixos
    if [ ! -e /etc/nixos/configuration.nix ]; then
      ${pkgs.coreutils}/bin/cat \
        /etc/nixos-template/configuration.nix \
        > /etc/nixos/configuration.nix
      ${pkgs.coreutils}/bin/chmod 0644 /etc/nixos/configuration.nix
    fi
  '';

  users.mutableUsers = false;
  # exe.dev provides the SSH login path outside the guest.
  users.allowNoPasswordLogin = true;
  users.groups.exedev.gid = 1000;
  users.users.root.hashedPassword = "!";
  users.users.exedev = {
    isNormalUser = true;
    uid = 1000;
    group = "exedev";
    description = "exe.dev user";
    home = "/home/exedev";
    createHome = true;
    hashedPassword = "!";
    shell = pkgs.bashInteractive;
    extraGroups = [ "wheel" ];
  };
  # exe.dev injects an OpenSSH daemon that drops privileges to this account.
  users.users.sshd = {
    isSystemUser = true;
    uid = 105;
    group = "nogroup";
    home = "/run/sshd";
    hashedPassword = "!";
    shell = pkgs.shadow;
  };

  security.sudo.enable = true;
  security.sudo.wheelNeedsPassword = false;

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "@wheel"
    ];
    auto-optimise-store = true;
  };

  environment.systemPackages = with pkgs; [
    bashInteractive
    cacert
    coreutils
    curl
    file
    findutils
    git
    gnugrep
    gnused
    gnutar
    gzip
    iproute2
    iputils
    jq
    less
    nano
    openssh
    procps
    ripgrep
    rsync
    sudo
    util-linux
    vim
    which
    xz
  ];

  environment.variables = {
    EDITOR = "vim";
    PAGER = "less";
    EXEDEV = "1";
  };

  environment.loginShellInit = ''
    if [ "$(id -u)" -eq 1000 ]; then
      export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
      export XDG_RUNTIME_DIR="/run/user/$(id -u)"
    fi
  '';

  environment.etc.gitconfig.text = ''
    [init]
      defaultBranch = main
  '';

  systemd.tmpfiles.rules = [
    "d /exe.dev 0755 root root -"
    "d /usr/local 0755 root root -"
    "d /usr/local/bin 0755 root root -"
    "d /home/exedev 0750 exedev exedev -"
    "d /home/exedev/.config 0750 exedev exedev -"
    "d /home/exedev/.config/shelley 0750 exedev exedev -"
    "d /home/exedev/.local 0750 exedev exedev -"
    "d /home/exedev/.local/bin 0750 exedev exedev -"
    "d /var/lib/systemd/linger 0755 root root -"
    "f /var/lib/systemd/linger/exedev 0644 root root -"
  ];

  systemd.settings.Manager = {
    LogLevel = "info";
    LogTarget = "console";
    DefaultOOMPolicy = "continue";
  };

  services.journald.extraConfig = ''
    Storage=persistent
  '';

  # exe.dev installs Shelley at /usr/local/bin/shelley when the OCI label is
  # present. These units match exeuntu's socket-activation contract.
  systemd.sockets.shelley = {
    description = "Shelley Socket";
    wantedBy = [ "sockets.target" ];
    socketConfig = {
      ListenStream = "127.0.0.1:9999";
      Accept = false;
    };
  };

  systemd.services.shelley = {
    description = "Shelley-the-Agent";
    bindsTo = [ "shelley.socket" ];
    after = [ "shelley.socket" ];
    unitConfig.ConditionPathExists = "/usr/local/bin/shelley";
    environment = {
      HOME = "/home/exedev";
      USER = "exedev";
      PATH = lib.mkForce "/usr/local/sbin:/usr/local/bin:/run/current-system/sw/bin:/usr/bin:/bin";
    };
    serviceConfig = {
      Type = "exec";
      User = "exedev";
      Group = "exedev";
      WorkingDirectory = "/home/exedev";
      ExecStart = "/usr/local/bin/shelley -debug -db /home/exedev/.config/shelley/shelley.db -config /exe.dev/shelley.json serve -systemd-activation -require-header X-Exedev-Userid";
      Restart = "on-failure";
      RestartSec = "5s";
      KillMode = "process";
      TimeoutStopSec = "10s";
      OOMScoreAdjust = -1;
      StandardOutput = "journal";
      StandardError = "journal";
      SyslogIdentifier = "shelley";
    };
  };

  # Run the setup script supplied with `ssh exe.dev new --setup-script ...`
  # once, as the login user, and remove it only after a successful run.
  systemd.services.exe-dev-setup = {
    description = "Run /exe.dev/setup on first boot";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    unitConfig.ConditionPathExists = "/exe.dev/setup";
    environment = {
      HOME = "/home/exedev";
      USER = "exedev";
      LOGNAME = "exedev";
      PATH = lib.mkForce "/usr/local/bin:/run/current-system/sw/bin:/usr/bin:/bin";
    };
    script = ''
      exec ${pkgs.bashInteractive}/bin/bash -c 'exec /exe.dev/setup'
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "exedev";
      Group = "exedev";
      WorkingDirectory = "/home/exedev";
      ExecStartPost = "+${pkgs.coreutils}/bin/rm -f /exe.dev/setup";
      StandardOutput = "journal";
      StandardError = "journal";
      SyslogIdentifier = "exe-setup";
    };
  };

  # exe.dev supplies the SSH login path; an in-guest sshd would be redundant.
  services.openssh.enable = false;
}
