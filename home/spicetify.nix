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
    theme = spicePkgs.themes.catppuccin;
    colorScheme = "mocha";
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
