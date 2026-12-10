{
  config,
  lib,
  pkgs,
  ...
}:

let
  inklingModelfile = pkgs.writeText "inkling-2-mini.Modelfile" ''
    FROM hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL
    # inkling2_loop's compute buffer exceeds VRAM at 128k/32k;
    # 16k + num_batch 256 fits comfortably alongside the desktop.
    PARAMETER num_ctx 16384
    PARAMETER num_batch 256
  '';
in
{
  services.ollama = {
    enable = true;

    # Prebuilt from cache.nixos-cuda.org (configured in modules/llm.nix);
    # native CUDA is faster and uses smaller compute buffers than Vulkan.
    package = pkgs.ollama-cuda;

    user = "ollama";
    group = "ollama";

    host = "127.0.0.1";
    port = 11434;

    modelsDir = "/var/lib/ollama";

    loadModels = [
      "qwen3.5:9b"
      "qwen2.5-coder:14b"
      "qwen2.5-coder:7b"
      "devstral-small-2:24b"
      # OMP's default for every role (config/omp/config.yml)
      "qwen3.6:35b-a3b"
      # Inkling 2 Mini (26B looped MoE, IQ4_NL GGUF; runs via Ollama's llama.cpp b12651+ runner on Linux)
      "hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL"
    ];

    environmentVariables = {

      OLLAMA_MAX_LOADED_MODELS = "1";

      # starts at boot but holds no VRAM until a model is requested, and
      # unloads it after 5 idle minutes (gpu-free does it at once)
      OLLAMA_KEEP_ALIVE = "5m";

      OLLAMA_FLASH_ATTENTION = "1";

      OLLAMA_KV_CACHE_TYPE = "q8_0";

      # repository agents need far more than the old 16k default; whatever
      # doesn't fit in VRAM, Ollama spills to the CPU
      OLLAMA_CONTEXT_LENGTH = "131072";
    };
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/ollama 0750 ollama ollama -"
  ];

  # Register the `inkling-2-mini` alias pointing at the Hugging Face GGUF blob
  # with a VRAM-safe context/batch cap (zero extra disk space).
  systemd.services.ollama-inkling-alias = {
    description = "Create VRAM-safe Ollama alias for Inkling 2 Mini";
    after = [
      "ollama.service"
      "ollama-model-loader.service"
    ];
    wants = [ "ollama.service" ];
    wantedBy = [ "multi-user.target" ];
    restartIfChanged = false;
    serviceConfig = import ../lib/hardening.nix // {
      # Run asynchronously so the polling loop does not block multi-user.target at boot.
      Type = "exec";
      DynamicUser = true;
      IPAddressAllow = "localhost";
      IPAddressDeny = "any";
      Environment = [ "OLLAMA_HOST=http://127.0.0.1:11434" ];
      ExecStart = lib.getExe (
        pkgs.writeShellApplication {
          name = "ollama-inkling-alias";
          runtimeInputs = [
            pkgs.coreutils
            config.services.ollama.package
          ];
          text = ''
            for _ in $(seq 15); do
              ollama list >/dev/null 2>&1 && break
              sleep 1
            done
            if ollama show hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL >/dev/null 2>&1; then
              ollama create inkling-2-mini -f ${inklingModelfile}
            fi
          '';
        }
      );
    };
  };

  users.users.ollama.extraGroups = [
    "video"
    "render"
  ];

  environment.shellAliases = {
    gpu-check = "systemctl list-units 'llama-*' --state=running --no-legend; ollama ps";
    # stopping the units leaves Ollama's loaded models in VRAM; unload them too
    gpu-free = "systemctl stop 'llama-*'; ollama ps | awk 'NR > 1 { print $1 }' | xargs -r -n1 ollama stop; ollama ps";
  };
}
