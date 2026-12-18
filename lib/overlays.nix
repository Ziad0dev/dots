{ inputs }:

# ghostty comes from nixpkgs (prebuilt on cache.nixos.org). The upstream
# flake's build was never in any configured cache, so every bump compiled it
# with Zig locally, and its output kept references to the Zig compiler and
# its package cache: a 3.2 GiB closure against 0.9 GiB for the same release.
[
  inputs.zig-overlay.overlays.default
  inputs.obsidian-extensions.overlays.default
  inputs.superwhisper.overlays.default
  (final: _prev: {
    soulseek-rs = final.callPackage ../pkgs/soulseek-rs.nix { };
    caelestia-blobs = final.callPackage ../pkgs/caelestia-blobs { };
    google-sans-flex = final.callPackage ../pkgs/google-sans-flex { };
    rise-theme-fonts = final.callPackage ../pkgs/rise-theme-fonts { };
    sweet-gtk = final.callPackage ../pkgs/sweet-gtk { };
    papirus-tinted = final.callPackage ../pkgs/papirus-tinted { };
    dots-cli = final.callPackage ../pkgs/dots-cli { };
  })
  (final: prev: {
    feather =
      if prev.lib.functionArgs prev.feather.override ? boost186 then
        (prev.feather.override {
          boost186 = final.boost;
          protobuf = final.protobuf.override {
            abseil-cpp = final.abseil-cpp.override { cxxStandard = "17"; };
          };
        }).overrideAttrs
          (old: {
            cmakeFlags = builtins.filter (f: !(prev.lib.hasPrefix "-DProtobuf_" f)) old.cmakeFlags;
          })
      else
        prev.feather;
  })
  # nixpkgs ships a stale pnpm deps hash for 6.0.2. Only applies while upstream
  # still has the broken hash, so it goes inert once nixpkgs is fixed.
  (final: prev: {
    typescript-language-server =
      if
        (prev.typescript-language-server.pnpmDeps.outputHash or null)
        == "sha256-MUSxDMlbG21KSesGdEvqa2kEpuVfLlXRUX1qV/FGsSo="
      then
        prev.typescript-language-server.overrideAttrs (
          finalAttrs: _old: {
            pnpmDeps = final.fetchPnpmDeps {
              inherit (finalAttrs) pname version src;
              pnpm = final.pnpm_12;
              fetcherVersion = 4;
              hash = "sha256-xR/EF60lVBsITKgH7wCM2wHM46PFQevD51KfCENSUH4=";
            };
          }
        )
      else
        prev.typescript-language-server;
  })
  # pyopenjtalk-plus 0.4.1-post9 changed two TypeError messages without
  # updating the corresponding test expectations.
  (_final: prev: {
    pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
      (_pyFinal: pyPrev: {
        pyopenjtalk-plus =
          if (pyPrev.pyopenjtalk-plus.version or null) == "0.4.1-post9" then
            pyPrev.pyopenjtalk-plus.overridePythonAttrs (old: {
              postPatch = (old.postPatch or "") + ''
                substituteInPlace tests/test_frontend.py \
                  --replace-fail 'match="must be str"' 'match="Expected str"'
                sed -i '/^def test_make_label_validation_error_should_not_break_next_call():$/,/^def test_make_label_missing_field_should_not_break_next_call():$/s/match="Expected str"/match="NJD feature field must be str"/' \
                  tests/test_frontend.py
              '';
            })
          else
            pyPrev.pyopenjtalk-plus;
      })
      # flask-wtf 1.3.0 marks itself broken when wtforms < 3.3.0, which breaks
      # calibre-web while nixpkgs still ships wtforms 3.2.1. Inert once nixpkgs
      # bumps wtforms >= 3.3.0.
      (_pyFinal: pyPrev: {
        wtforms = pyPrev.wtforms.overridePythonAttrs (
          old:
          prev.lib.optionalAttrs (prev.lib.versionOlder (old.version or "0") "3.3.0") rec {
            version = "3.3.0";
            src = prev.fetchFromGitHub {
              owner = "pallets-eco";
              repo = "wtforms";
              tag = version;
              hash = "sha256-W9UODq3UFk4ot0NMjzxOiGM7hXeygybzVzhY9/1cakI=";
            };
          }
        );
      })
    ];
  })
  # Calibre enables speech support on Linux but depends on speechd-minimal,
  # which removes the Python client API that Calibre imports at runtime.
  (
    final: prev:
    prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux (
      let
        # speechd sets strictDeps but only lists python in buildInputs, so
        # configure finds no interpreter and silently skips the bindings.
        calibrePy = final.python3Packages;
        speechdWithPython =
          (prev.speechd.override {
            python3Packages = calibrePy;
          }).overrideAttrs
            (old: {
              nativeBuildInputs = old.nativeBuildInputs ++ [ calibrePy.python ];
            });
      in
      {
        calibre = prev.calibre.overrideAttrs (old: {
          postInstall = (old.postInstall or "") + ''
            mkdir -p "$out/lib/calibre"
            cp -a ${speechdWithPython}/${calibrePy.python.sitePackages}/speechd \
              "$out/lib/calibre/"
          '';

          preInstallCheck = (old.preInstallCheck or "") + ''
            export PYTHONPATH="$out/lib/calibre''${PYTHONPATH:+:$PYTHONPATH}"
          '';

          preFixup = ''
            qtWrapperArgs+=(--prefix PYTHONPATH : "$out/lib/calibre")
          ''
          + (old.preFixup or "");
        });
      }
    )
  )
  # Ollama 0.40.18 bumps its bundled llama.cpp to b12651 (PR #19865), enabling
  # Inkling 2 Mini GGUF (inkling2_loop) on Linux. Inert once nixpkgs >= 0.40.18.
  (
    final: prev:
    let
      bumpOllama =
        pkg:
        if prev.lib.versionOlder (pkg.version or "0") "0.40.18" then
          pkg.overrideAttrs (
            finalAttrs: old:
            let
              llamaCppVersion = "b12651";
              llamaCppSrc = final.fetchFromGitHub {
                owner = "ggml-org";
                repo = "llama.cpp";
                tag = llamaCppVersion;
                hash = "sha256-GNdA6CFxrkFNSocjHhZT2ML53WkdvTSQBMieitPR1ts=";
              };
            in
            {
              version = "0.40.18";
              src = final.fetchFromGitHub {
                owner = "ollama";
                repo = "ollama";
                tag = "v${finalAttrs.version}";
                hash = "sha256-MO0AsCSNmrjf63NrdYzBDBL/xEftrHAacsf4gSXZf8g=";
              };
              vendorHash = "sha256-1mzJrZUHH2ouP6I+LVojHbft7No5AumqKZVq0I/Ubsg=";
              passthru = (old.passthru or { }) // {
                inherit llamaCppSrc llamaCppVersion;
              };
            }
          )
        else
          pkg;
    in
    {
      ollama = bumpOllama prev.ollama;
      ollama-vulkan = bumpOllama prev.ollama-vulkan;
    }
  )
  # nixpkgs' fetch 2.3.0 predates show_title=0 and custom_* static fields,
  # which we use in config/fetch/config to hide user@host and hardware specs.
  (final: prev: {
    fetch =
      if (prev.fetch.version or "") == "2.3.0" then
        prev.fetch.overrideAttrs {
          version = "2.3.0-unstable-2026-11-30";
          src = final.fetchFromGitHub {
            owner = "areofyl";
            repo = "fetch";
            rev = "590525303be9ea7cc3f163a0cf3543131e426954";
            hash = "sha256-OjI6LFj7n5ffXiHnbSARKP/jUUK+O/fQpUHtxPsJfVc=";
          };
        }
      else
        prev.fetch;
  })
  # Kiwix Desktop compiles hardcoded light QSS into the binary and renders ZIM
  # pages in QtWebEngine without dark mode. Remap its built-in QSS to dark
  # defaults, append $XDG_STATE_HOME/dots/theme/kiwix.qss if present so it
  # follows themectl, and enable Chromium force-dark for article pages.
  (
    _final: prev:
    prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
      kiwix = prev.kiwix.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          for f in resources/css/*.css; do
            sed -i -E \
              -e 's/\bwhite\b/#0d0d10/gi' \
              -e 's/#ffffff\b/#0d0d10/gi' \
              -e 's/#fff\b/#0d0d10/gi' \
              -e 's/#eaecf0\b/#17171c/gi' \
              -e 's/#d9e9ff\b/#1e293b/gi' \
              -e 's/#cccccc\b/#2e2e36/gi' \
              -e 's/#ccc\b/#2e2e36/gi' \
              -e 's/#666666\b/#a0a0ab/gi' \
              -e 's/#666\b/#a0a0ab/gi' \
              -e 's/#444444\b/#a0a0ab/gi' \
              -e 's/#3b3b3b\b/#a0a0ab/gi' \
              -e 's/\bblack\b/#f0f0f5/gi' \
              -e 's/#000000\b/#f0f0f5/gi' \
              -e 's/#3366cc\b/#60a5fa/gi' \
              "$f"
          done
          sed -i 's/color: black;/color: #f0f0f5;/g; s/color: #666666;/color: #a0a0ab;/g' \
            src/contenttypefilter.cpp
          substituteInPlace src/kiwixapp.cpp \
            --replace-fail \
              'setStyleSheet(getFileContent(":/css/style.css"));' \
              'QString css = getFileContent(":/css/style.css"); QFile dotsCss(qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state") + "/dots/theme/kiwix.qss"); if (dotsCss.open(QIODevice::ReadOnly | QIODevice::Text)) css += "\n" + QString::fromUtf8(dotsCss.readAll()); setStyleSheet(css);'
        '';
        preFixup = ''
          qtWrapperArgs+=(--set QTWEBENGINE_CHROMIUM_FLAGS "--force-dark-mode --enable-features=WebContentsForceDark")
        ''
        + (old.preFixup or "");
      });
    }
  )
]
