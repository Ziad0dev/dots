{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let
  modelDir = "/var/lib/dots/models";

  # CUDA build for every GPU generation nixpkgs targets, so nothing here is
  # tied to one card. The NixOS CUDA cache (nix.settings below) serves it
  # prebuilt: it's downloaded, never compiled on this machine.
  llama = pkgs.llama-cpp.override { cudaSupport = true; };

  freeGpu = pkgs.writeShellApplication {
    name = "free-gpu";
    runtimeInputs = with pkgs; [
      curl
      jq
    ];
    text = ''
      api=http://127.0.0.1:11434
      models=$(curl -sf --max-time 2 "$api/api/ps" | jq -r '.models[]?.name') || exit 0
      while IFS= read -r m; do
        [ -n "$m" ] || continue
        payload=$(jq -n --arg m "$m" '{model: $m, keep_alive: 0}')
        curl -sf --max-time 5 "$api/api/generate" -d "$payload" >/dev/null || true
      done <<< "$models"
    '';
  };

  sandbox = import ../lib/hardening.nix // {
    DynamicUser = true;
    PrivateUsers = true;
    # needs NVIDIA GPU devices for CUDA
    PrivateDevices = false;
    ProtectSystem = "strict";
    MemoryDenyWriteExecute = true;
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_UNIX"
    ];
  };

  # One unit per model, all on :8080 but the FIM one. Where layers and MoE
  # experts go is left to llama-server's --fit (on by default): it sizes them
  # to the VRAM that's free when the unit starts, so no card size or layer
  # count is written down here. -c is the context each model is used with.
  models = {
    llama-qwen4 = {
      description = "Qwen4 35B-A3B Cloudroom 2bit (uncensored MoE, lazy-mmap PLE)";
      file = "Qwen4-35B-A3B-Cloudroom-2bit.gguf";
      # --lazy-mode on + --load-mode mmap streams the bundled 10.7 GiB PLE from
      # disk on demand; avoid -ot here because manual tensor overrides disable
      # --fit and OOM when the desktop already uses VRAM.
      args = "--load-mode mmap --lazy-mode on -c 32768 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0 --ubatch-size 1024 --batch-size 2048 --temp 0.6 --top-p 0.95 --top-k 20";
    };
    llama-uncensored = {
      description = "Huihui Qwen3.5-9B abliterated (uncensored general)";
      file = "Huihui-Qwen3.5-9B-abliterated.Q6_K.gguf";
      args = "-c 16384 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0";
    };
    llama-hermes = {
      description = "Hermes 4 14B (steerable)";
      file = "NousResearch_Hermes-4-14B-IQ4_XS.gguf";
      args = "-c 8192 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0";
    };
    llama-sec = {
      description = "WhiteRabbitNeo V3-7B (security)";
      file = "WhiteRabbitNeo_WhiteRabbitNeo-V3-7B-Q5_K_M.gguf";
      args = "-c 16384 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0";
    };
    llama-agent = {
      description = "Qwen2.5-Coder-14B (agent / tool-calling)";
      file = "Qwen2.5-Coder-14B-Instruct-Q4_K_M.gguf";
      args = "-c 16384 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0";
    };
    llama-gemma = {
      description = "Gemma 4 12B Unified (general / vision / audio)";
      file = "gemma-4-12B-it-Q4_K_M.gguf";
      args = "-c 16384 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0 --temp 1.0 --top-p 0.95 --top-k 64";
    };
    llama-coder = {
      description = "Gemma 4 26B A4B MoE UD-IQ4_XS (coding / agentic)";
      file = "gemma-4-26B-A4B-it-UD-IQ4_XS.gguf";
      args = "-c 32768 --flash-attn on --jinja --no-mmproj-offload --cache-type-k q8_0 --cache-type-v q8_0 --ubatch-size 1024 --batch-size 2048 --temp 1.0 --top-p 0.95 --top-k 64";
    };
    llama-inkling = {
      description = "Inkling 2 Mini 26B-A3B looped MoE UD-IQ3_XXS (agentic coding)";
      file = "Inkling-2-Mini-UD-IQ3_XXS.gguf";
      # looped layers run several passes per token, so it decodes ~3x slower
      # than the other MoEs; 16k + ubatch 512 keeps it fully on the GPU
      args = "-c 16384 --load-mode none --flash-attn on --jinja --no-mmproj-offload --cache-type-k q8_0 --cache-type-v q8_0 --ubatch-size 512";
    };
    llama-bonsai = {
      description = "Ternary-Bonsai 2.5 27B Q2_0-mtp (fast ternary + MTP)";
      file = "Ternary-Bonsai-2.5-27B-Q2_0-mtp.gguf";
      args = "-c 32768 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0 --ubatch-size 1024 --batch-size 2048";
    };
    llama-minicpm = {
      description = "MiniCPM5 15B-A2.5B MoE (fast general)";
      file = "MiniCPM5-15B-A2.5B-Q4_K_M.gguf";
      args = "-c 32768 --flash-attn on --jinja --cache-type-k q8_0 --cache-type-v q8_0 --ubatch-size 1024 --batch-size 2048";
    };
    llama-fim = {
      description = "Qwen2.5-Coder-3B FIM (llama.vim)";
      file = "qwen2.5-coder-3b-q8_0.gguf";
      port = 8012;
      args = "-c 8192 --flash-attn on";
    };
  };

  # every unit that holds the GPU: one runs at a time, and the user may start
  # and stop each without sudo (the polkit rule below, with ollama)
  gpuUnits = [ "llama-cpp" ] ++ builtins.attrNames models;

  # a missing model would fail and retry every 5 min until someone notices;
  # skip the start instead (the unit just stays inactive)
  gpuUnit = self: model: {
    conflicts = map (u: "${u}.service") (lib.remove self gpuUnits);
    unitConfig = {
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
      ConditionPathExists = model;
    };
    wantedBy = lib.mkForce [ ];
    serviceConfig.ExecStartPre = "${lib.getExe freeGpu}";
  };
in
{
  nix.settings = {
    extra-substituters = [ "https://cache.nixos-cuda.org" ];
    extra-trusted-public-keys = [
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };

  services.llama-cpp = {
    enable = true;
    package = llama;
    settings = {
      model = "${modelDir}/Qwen3.5-9B-Q6_K.gguf";
      host = "127.0.0.1";
      port = 8080;
      ctx-size = 16384;
      flash-attn = "on";
    };
  };

  systemd.services = {
    llama-cpp = gpuUnit "llama-cpp" config.services.llama-cpp.settings.model;
  }
  // lib.mapAttrs (
    name: m:
    lib.recursiveUpdate (gpuUnit name "${modelDir}/${m.file}") {
      inherit (m) description;
      serviceConfig = sandbox // {
        ExecStart = "${llama}/bin/llama-server -m ${modelDir}/${m.file} --host 127.0.0.1 --port ${toString (m.port or 8080)} ${m.args}";
      };
    }
  ) models;

  # By user, not session: ghostty and the Quickshell bar (whose Oracle starts
  # these) run as systemd user services, outside the login session, where
  # polkit sees no active session and refused them. The unit list keeps it narrow.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      var units = ${builtins.toJSON (map (u: "${u}.service") (gpuUnits ++ [ "ollama" ]))};
      if (action.id == "org.freedesktop.systemd1.manage-units"
          && subject.user == "${username}"
          && units.indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';

  systemd.tmpfiles.rules = [
    "d /var/lib/dots/models 0755 ${username} users -"
  ];

  environment.systemPackages = with pkgs; [
    nvtop
    omp
    llama
  ];
}
