{
  pkgs,
  diskoPkg ? null,
  scriptsSrc,
}:

let
  installerFiles = pkgs.runCommand "dots-install-src" { } ''
    mkdir -p "$out"
    cp ${scriptsSrc}/dots-install.py "$out/dots-install.py"
    cp -r ${scriptsSrc}/dots_install "$out/dots_install"
  '';
  linuxInputs = pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux (
    [
      pkgs.util-linux
      pkgs.iproute2
      pkgs.mkpasswd
    ]
    ++ pkgs.lib.optional (diskoPkg != null) diskoPkg
  );
in
pkgs.writeShellApplication {
  name = "dots-install";
  runtimeInputs = [
    pkgs.python3
    pkgs.git
  ]
  ++ linuxInputs;
  text = ''
    export DOTS_INSTALL_BIN="$0"
    exec python3 -I "${installerFiles}/dots-install.py" "$@"
  '';
}
