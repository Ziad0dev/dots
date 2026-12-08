{
  config,
  lib,
  pkgs,
}:

let
  cfg = config.zi.offline;
  catalog = import ./catalog.nix;
  offline = import ./packages.nix { inherit pkgs; };
  inherit (lib) optional optionals;

  library = "${cfg.kiwix.dir}/library.xml";
  stateDir = "/var/lib/offline-sync";
  optVal = cond: val: if cond then val else null;

  # one entry per book; a book in several sets stays in the first set's dir
  books = lib.attrValues (
    lib.foldl' (acc: item: if acc ? ${item.book} then acc else acc // { ${item.book} = item; }) { } (
      lib.concatMap (
        set:
        map (book: {
          inherit book;
          dir = cfg.kiwix.setDirs.${set} or cfg.kiwix.dir;
        }) catalog.kiwix.${set}.books
      ) cfg.kiwix.sets
      ++ map (book: {
        inherit book;
        inherit (cfg.kiwix) dir;
      }) cfg.kiwix.extraBooks
    )
  );

  kiwixDirs = lib.unique ([ cfg.kiwix.dir ] ++ map (b: b.dir) books);
  dataDirs = lib.unique (
    optionals cfg.kiwix.enable kiwixDirs
    ++ optional cfg.maps.enable cfg.maps.dir
    ++ optional cfg.docs.enable cfg.docs.dir
    ++ optional cfg.apps.enable cfg.apps.dir
    ++ optional cfg.navigation.enable cfg.navigation.dir
  );
  archiveDirs = lib.unique (
    optional (cfg.archive.cacheDir != null) cfg.archive.cacheDir
    ++ optional (cfg.archive.bundle != null) (dirOf cfg.archive.bundle)
    ++ lib.attrValues cfg.archive.models
  );

  syncConfig = pkgs.writeText "offline-sync.json" (
    builtins.toJSON {
      inherit stateDir;
      inherit (cfg.sync) downloadLimit;
      kiwix = {
        inherit (cfg.kiwix) enable;
        library = optVal cfg.kiwix.enable library;
        books = optionals cfg.kiwix.enable books;
        shelf = optVal cfg.kiwix.enable cfg.kiwix.shelf;
      };
      maps = {
        inherit (cfg.maps) enable refreshDays;
        dir = optVal cfg.maps.enable cfg.maps.dir;
      };
      docs = {
        inherit (cfg.docs) enable;
        dir = optVal cfg.docs.enable cfg.docs.dir;
        files = catalog.docs // cfg.docs.extra;
      };
      apps = {
        inherit (cfg.apps)
          enable
          abi
          fdroid
          direct
          ;
        dir = optVal cfg.apps.enable cfg.apps.dir;
      };
      navigation = {
        inherit (cfg.navigation)
          enable
          regions
          languages
          ;
        dir = optVal cfg.navigation.enable cfg.navigation.dir;
        listen = "tcp://127.0.0.1:${toString cfg.navigation.routingPort}";
      };
      archive = {
        inherit (cfg.archive) cacheDir flake bundle;
        # created by the user before root copies the models into them
        modelDirs = lib.attrValues cfg.archive.models;
      };
    }
  );

  sandbox = {
    NoNewPrivileges = true;
    PrivateTmp = true;
    PrivateDevices = true;
    ProtectSystem = "strict";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectClock = true;
    ProtectHostname = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    SystemCallArchitectures = "native";
    UMask = "0022";
    Nice = 19;
    IOSchedulingClass = "idle";
  };

  # The download and archive jobs write to directories that may not exist
  # yet, and systemd builds a unit's mount namespace before any of its
  # commands run: a missing ReadWritePaths entry fails the whole unit. They
  # run as the user, so "full" (read-only /usr, /boot, /etc) plus the user's
  # own permissions bound them, and they create their directories themselves.
  userJob = sandbox // {
    ProtectSystem = "full";
  };

  # Quote an argument for systemd ExecStart= (escape quotes, backslashes and % specifiers).
  systemdArg =
    s:
    ''"${
      lib.replaceStrings
        [
          "\\"
          "\""
          "%"
        ]
        [
          "\\\\"
          "\\\""
          "%%"
        ]
        s
    }"'';
in
{
  inherit
    offline
    library
    stateDir
    optVal
    kiwixDirs
    dataDirs
    archiveDirs
    syncConfig
    sandbox
    userJob
    systemdArg
    ;
}
