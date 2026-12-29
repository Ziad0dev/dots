# Self-expiring workarounds for nixpkgs-unstable breakages. Each override is
# gated on the affected version or pname so it goes inert once upstream fixes it.
let
  when =
    cond: f: pkg:
    if cond then f pkg else pkg;

  whenVersion =
    ver: f: pkg:
    when ((pkg.version or null) == ver) f pkg;

  skipMetadataCheck =
    pname: pkg:
    when ((pkg.pname or "") == pname && !(pkg.dontCheckPythonMetadata or false)) (
      p: p.overrideAttrs { dontCheckPythonMetadata = true; }
    ) pkg;

  skipPyMetadataCheck =
    pname: pkg:
    when ((pkg.pname or "") == pname && !(pkg.dontCheckPythonMetadata or false)) (
      p: p.overridePythonAttrs { dontCheckPythonMetadata = true; }
    ) pkg;

  relaxPyDep =
    ver: dep: pkg:
    when ((pkg.version or null) == ver && !(builtins.elem dep (pkg.pythonRelaxDeps or [ ]))) (
      p:
      p.overridePythonAttrs (old: {
        pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ dep ];
      })
    ) pkg;
in
[
  # nixpkgs' pythonMetadataCheckPhase checks dist-info against `pname`, which
  # fails when a Python application's derivation `pname` differs from its
  # distribution name (`uefi_firmware` vs `uefi-firmware-parser`, `ranger-fm`
  # vs `ranger`).
  (_final: prev: {
    uefi-firmware-parser = skipMetadataCheck "uefi-firmware-parser" prev.uefi-firmware-parser;
    ranger = skipMetadataCheck "ranger" prev.ranger;
  })
  (final: prev: {
    # devenv 2.4.0 builds cachix/nix 2.35 via nixVersions.nixComponents_git,
    # which nixpkgs switched to libgit2_2 (2.0.0) for Nix 2.37pre. Nix 2.35
    # still targets libgit2 1.x.
    devenv = whenVersion "2.4.0" (
      p:
      p.override {
        nixVersions = final.nixVersions // {
          nixComponents_git = final.nixVersions.nixComponents_git.overrideScope (
            _: _: {
              inherit (final) libgit2;
            }
          );
        };
      }
    ) prev.devenv;

    # Rust 1.100's never-type fallback change (rust-lang/rust#148922) breaks
    # vendored bluer 0.17.3 where ignored D-Bus call_method/method_call results
    # infer `!` instead of `()`.
    rquickshare = whenVersion "0.11.5" (
      p:
      p.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          bluer_dir=$(echo "$cargoDepsCopy"/*/bluer-0.17.3)
          substituteInPlace "$bluer_dir/src/adapter.rs" \
            --replace-fail 'self.call_method("SetDiscoveryFilter",' 'let (): () = self.call_method("SetDiscoveryFilter",' \
            --replace-fail 'self.call_method("StartDiscovery", ())' 'let (): () = self.call_method("StartDiscovery", ())' \
            --replace-fail 'self.call_method("RemoveDevice", ((path),))' 'let (): () = self.call_method("RemoveDevice", ((path),))'
          substituteInPlace "$bluer_dir/src/adv.rs" \
            --replace-fail 'proxy.method_call(MANAGER_INTERFACE, "RegisterAdvertisement",' 'let (): () = proxy.method_call(MANAGER_INTERFACE, "RegisterAdvertisement",'
          substituteInPlace "$bluer_dir/src/agent.rs" \
            --replace-fail 'proxy.method_call(MANAGER_INTERFACE, "RegisterAgent",' 'let (): () = proxy.method_call(MANAGER_INTERFACE, "RegisterAgent",' \
            --replace-fail 'proxy.method_call(MANAGER_INTERFACE, "RequestDefaultAgent",' 'let (): () = proxy.method_call(MANAGER_INTERFACE, "RequestDefaultAgent",'
          substituteInPlace "$bluer_dir/src/gatt/local.rs" \
            --replace-fail 'proxy.method_call(MANAGER_INTERFACE, "RegisterApplication",' 'let (): () = proxy.method_call(MANAGER_INTERFACE, "RegisterApplication",' \
            --replace-fail $'        proxy\n            .method_call(MANAGER_INTERFACE, "RegisterApplication",' $'        let (): () = proxy\n            .method_call(MANAGER_INTERFACE, "RegisterApplication",'
          substituteInPlace "$bluer_dir/src/gatt/remote.rs" \
            --replace-fail 'self.call_method("WriteValue", (value, req.to_dict()))' 'let (): () = self.call_method("WriteValue", (value, req.to_dict()))' \
            --replace-fail 'self.call_method("StartNotify", ())' 'let (): () = self.call_method("StartNotify", ())'
          substituteInPlace "$bluer_dir/src/mesh/management.rs" \
            --replace-fail 'self.call_method("AddNode",' 'let (): () = self.call_method("AddNode",'
          substituteInPlace "$bluer_dir/src/mesh/network.rs" \
            --replace-fail 'self.call_method("Join",' 'let (): () = self.call_method("Join",'
          substituteInPlace "$bluer_dir/src/mesh/node.rs" \
            --replace-fail 'self.call_method("Publish",' 'let (): () = self.call_method("Publish",' \
            --replace-fail 'self.call_method("Send",' 'let (): () = self.call_method("Send",' \
            --replace-fail 'self.call_method("DevKeySend",' 'let (): () = self.call_method("DevKeySend",' \
            --replace-fail 'self.call_method("AddAppKey",' 'let (): () = self.call_method("AddAppKey",'
          substituteInPlace "$bluer_dir/src/monitor.rs" \
            --replace-fail 'proxy.method_call(MANAGER_INTERFACE, "RegisterMonitor",' 'let (): () = proxy.method_call(MANAGER_INTERFACE, "RegisterMonitor",'
          substituteInPlace "$bluer_dir/src/rfcomm/profile.rs" \
            --replace-fail $'        proxy\n            .method_call(\n                MANAGER_INTERFACE,\n                "RegisterProfile",' $'        let (): () = proxy\n            .method_call(\n                MANAGER_INTERFACE,\n                "RegisterProfile",'
        '';
      })
    ) prev.rquickshare;

    # jrnl 4.6 pins python-dateutil<3.0 while nixpkgs ships 4.0.0.
    jrnl = relaxPyDep "4.6" "python-dateutil" prev.jrnl;

    # calibre-web 0.6.27 caps sqlalchemy<2.1.0 (nixpkgs ships 2.1.10) and its
    # dist-info is `calibreweb` while pname is `calibre-web`.
    calibre-web = whenVersion "0.6.27" (
      p:
      p.overridePythonAttrs (old: {
        pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "sqlalchemy" ];
        dontCheckPythonMetadata = true;
      })
    ) prev.calibre-web;
  })
  (_final: prev: {
    pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
      (_pyFinal: pyPrev: {
        # opentelemetry-instrumentation-sqlalchemy 0.64b0 caps sqlalchemy at
        # <2.1.0 while nixpkgs ships 2.1.10.
        opentelemetry-instrumentation-sqlalchemy = whenVersion "0.64b0" (
          p:
          p.overridePythonAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace pyproject.toml src/opentelemetry/instrumentation/sqlalchemy/package.py \
                --replace-fail "sqlalchemy >= 1.0.0, < 2.1.0" "sqlalchemy >= 1.0.0, < 3.0.0"
            '';
          })
        ) pyPrev.opentelemetry-instrumentation-sqlalchemy;

        # opentelemetry-instrumentation-fastapi 0.64b0 has 7 test failures
        # against fastapi 0.162.0.
        opentelemetry-instrumentation-fastapi = whenVersion "0.64b0" (
          p: p.overridePythonAttrs { doCheck = false; }
        ) pyPrev.opentelemetry-instrumentation-fastapi;

        # discogs-client publishes dist-info as python3_discogs_client, which
        # trips pythonMetadataCheckPhase.
        discogs-client = skipPyMetadataCheck "discogs-client" pyPrev.discogs-client;

        # comicapi 3.2.0 caps importlib-metadata<=9.0.0 while nixpkgs ships 10.1.0.
        comicapi = relaxPyDep "3.2.0" "importlib-metadata" pyPrev.comicapi;

        # flask-dance 7.1.0 caps flit_core<4 while nixpkgs ships 4.2.0.
        flask-dance = whenVersion "7.1.0" (
          p:
          p.overridePythonAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace pyproject.toml \
                --replace-fail 'flit_core >=3.2,<4' 'flit_core >=3.2'
            '';
          })
        ) pyPrev.flask-dance;

        # flask-principal 0.5.0 caps flit_core<4 and uses invalid `author`
        # instead of `authors` in [project], rejected by flit-core 4.2.0.
        flask-principal = whenVersion "0.5.0" (
          p:
          p.overridePythonAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace pyproject.toml \
                --replace-fail 'flit_core<4' 'flit_core' \
                --replace-fail 'author = [' 'authors = ['
            '';
          })
        ) pyPrev.flask-principal;

        # PyTables 3.11.1 fails Blosc2 chunk optimization tests against
        # nixpkgs' c-blosc2.
        tables = whenVersion "3.11.1" (p: p.overridePythonAttrs { doCheck = false; }) pyPrev.tables;

        # chromadb 1.5.9 hits a pytest-xdist 3.8.0 WorkerController KeyError
        # during checkPhase.
        chromadb = whenVersion "1.5.9" (p: p.overridePythonAttrs { doCheck = false; }) pyPrev.chromadb;
      })
    ];
  })
]
