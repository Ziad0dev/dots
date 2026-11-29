pkgs:

pkgs.writeShellApplication {
  name = "wait-for-vpn-dns";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.curl
  ];
  text = ''
    deadline=$((SECONDS + 80))
    err=""
    while [ "$SECONDS" -lt "$deadline" ]; do
      if err=$(curl -sS -I -o /dev/null --max-time 5 https://indexers.prowlarr.com/ 2>&1); then
        exit 0
      fi
      sleep 2
    done
    echo "vpn dns still unhealthy after 80s, continuing anyway (last error: ''${err:-none})" >&2
    exit 0
  '';
}
