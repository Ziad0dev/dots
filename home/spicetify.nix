{
  inputs,
  pkgs,
  ...
}:
let
  spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  programs.spicetify = {
    enable = true;
    theme = spicePkgs.themes.catppuccin // {
      # catppuccin's theme.js looks up assets/${colorScheme}/equalizer-animated-*.gif,
      # which doesn't exist for colorScheme = "custom"; point it at mocha's red gif.
      additionalCss = ''
        :root {
          --spice-equalizer: url("mocha/equalizer-animated-red.gif") !important;
        }
      '';
    };
    colorScheme = "custom";
    customColorScheme = {
      # Spicetify — crimson blood red
      text = "F5E6E8";
      subtext = "C99AA3";
      main = "170509";
      main-elevated = "260910";
      highlight = "2D0A13";
      highlight-elevated = "3D0E1A";
      sidebar = "110407";
      player = "090204";
      card = "260910";
      shadow = "090204";
      selected-row = "DC143C";
      button = "B91C1C";
      button-active = "DC143C";
      button-disabled = "6E2230";
      tab-active = "260910";
      notification = "260910";
      notification-error = "FF2A4B";
      equalizer = "000000";
      misc = "3D0E1A";

      # Catppuccin palette keys consumed by catppuccin's user.css / theme.js
      crust = "090204";
      mantle = "110407";
      base = "170509";
      surface0 = "260910";
      surface1 = "3D0E1A";
      surface2 = "541424";
      overlay0 = "6E2230";
      overlay1 = "8C2B3C";
      overlay2 = "A8384A";
      rosewater = "F5D0D6";
      flamingo = "E88D9B";
      pink = "E04766";
      maroon = "B91C1C";
      red = "DC143C";
      peach = "D9383A";
      yellow = "E06B6B";
      green = "C81D3A";
      teal = "A81B33";
      sapphire = "9E1930";
      blue = "B91C1C";
      sky = "D12C49";
      mauve = "991B1B";
      lavender = "E55B75";
    };
    enabledExtensions = with spicePkgs.extensions; [
      adblockify
      autoSkipVideo
      beautifulLyrics
      fullAlbumDate
      goToSong
      hidePodcasts
      keyboardShortcut
      listPlaylistsWithSong
      playNext
      powerBar
      queueTime
      shuffle
      songStats
      trashbin
      volumePercentage
    ];
    enabledSnippets = with spicePkgs.snippets; [
      hideAudiobooksButton
      hideDownloadButton
      hidePodcastButton
      hideScrollThroughPreviews
      hideWhatsNewButton
      modernScrollbar
      moreVisibleUnplayableTracks
      pointer
      removeEpLikes
      smoothProgressBar
    ];
    enabledCustomApps = with spicePkgs.apps; [
      betterLibrary
      historyInSidebar
      localFiles
      lyricsPlus
      marketplace
      nameThatTune
      ncsVisualizer
      newReleases
      reddit
    ];
  };
}
