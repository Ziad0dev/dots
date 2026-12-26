{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  phoenixPkg = config.programs.nixcord.finalPackage.phoenix;

  # nixcord's external-launcher.patch context on crates/ui-desktop/src/lib.rs
  # drifted by one trailing line in 0.8.8-unstable-2026-12-26. Inert once
  # nixcord updates sunbird past this version.
  upstreamSunbird = inputs.nixcord.packages.${pkgs.stdenv.hostPlatform.system}.sunbird;
  sunbirdPkg =
    if (upstreamSunbird.version or "") == "0.8.8-unstable-2026-12-26" then
      upstreamSunbird.overrideAttrs (old: {
        patches = builtins.filter (p: !(lib.hasSuffix "external-launcher.patch" (toString p))) (
          old.patches or [ ]
        );
        postPatch = (old.postPatch or "") + ''
          substituteInPlace crates/runtime-desktop/src/managed.rs \
            --replace-fail \
              'let origin = classify(path, managed_path());' \
              'let origin = Loader::Development(path);'

          substituteInPlace crates/ui-desktop/src/lib.rs \
            --replace-fail \
              $'pub fn launcher() -> Option<PathBuf> {\n   Os::launcher()\n}' \
              $'pub fn launcher() -> Option<PathBuf> {\n   std::env::var_os("SUNBIRD")\n      .map(PathBuf::from)\n      .filter(|path| path.starts_with(env!("NIX_STORE")))\n      .filter(|path| {\n         if cfg!(target_os = "macos") {\n            path.join("Contents/Info.plist").is_file()\n         } else {\n            path.is_file()\n         }\n      })\n}' \
            --replace-fail \
              $'pub fn set_autostart(mode: Autostart) -> Result<(), Error> {\n   Os::set_autostart(mode)\n}' \
              $'pub fn set_autostart(_mode: Autostart) -> Result<(), Error> {\n   Err(Error::Unsupported)\n}' \
            --replace-fail \
              $'pub fn claim_links() -> Result<(), Error> {\n   Os::claim_links()\n}' \
              $'pub fn claim_links() -> Result<(), Error> {\n   Err(Error::Unsupported)\n}' \
            --replace-fail \
              $'pub fn claim_startup() -> Result<(), Error> {\n   Os::claim_startup()\n}' \
              $'pub fn claim_startup() -> Result<(), Error> {\n   Err(Error::Unsupported)\n}'

          substituteInPlace crates/ui-desktop/src/linux.rs \
            --replace-fail \
              'let mut python = Command::new("python3");' \
              $'let interpreter = env::var_os("SUNBIRD_TRAY_PYTHON").unwrap_or_else(|| "python3".into());\n   let mut python = Command::new(interpreter);'
        '';
      })
    else
      upstreamSunbird;

  # Alias `discord` -> `discord-phoenix` so existing desktop entries, Hyprland
  # binds, and x-scheme-handler/discord route straight to Phoenix + Sunbird.
  discordCompat = pkgs.runCommand "discord-phoenix-compat" { } ''
    mkdir -p "$out/bin"
    ln -s "${phoenixPkg}/bin/discord-phoenix" "$out/bin/discord"
  '';

  sunbirdPlugins = [
    "anonymise-file-names"
    "clear-urls"
    "desktop-themes"
    "disable-call-idle"
    "fakenitro"
    "game-activity-toggle"
    "gif-names"
    "gif-provider-switcher"
    "member-count"
    "message-logger"
    "no-ads"
    "no-pending-count"
    "no-telemetry"
    "permissions-viewer"
    "reverse-image-search"
    "silent-typing"
    "translate"
    "unsuppress-embeds"
  ];
in
{
  programs.nixcord = {
    enable = true;
    discord = {
      electron.enable = false;
      phoenix = {
        enable = true;
        clientMod = "sunbird";
        sunbird.package = sunbirdPkg;
      };
    };
    config.plugins.sunbird =
      lib.genAttrs sunbirdPlugins (_: {
        enable = true;
      })
      // {
        desktop-themes = {
          enable = true;
          theme = "file:dots.theme.css";
        };
      };
  };

  home.packages = [ discordCompat ];

  # Live theme symlink for Sunbird's `desktop-themes` plugin
  xdg.dataFile."discord-phoenix/sunbird/themes/dots.theme.css".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/vencord.css";
}
