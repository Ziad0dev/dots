{
  config,
  lib,
  pkgs,
  ...
}:

let

  base00 = "#161616";
  base01 = "#262626";
  base02 = "#393939";
  base04 = "#dde1e6";
  base05 = "#f2f4f8";
  blue = "#33b1ff";
  purple = "#be95ff";
  pink = "#ee5396";

  # SyncTeX passes the PDF's line and source path from the viewer; validate the
  # line number and pass both via env so a crafted filename cannot inject Vim
  # Ex commands.
  nvimSynctex = pkgs.writeShellApplication {
    name = "nvim-synctex";
    runtimeInputs = [ pkgs.neovim ];
    text = ''
      line="''${1:-}"
      file="''${2:-}"
      [[ "$line" =~ ^[0-9]+$ ]] || exit 2
      [ -n "$file" ] || exit 2
      [[ "$file" != *$'\n'* && "$file" != *$'\r'* ]] || exit 2
      export SYNCTEX_LINE="$line"
      export SYNCTEX_FILE="$file"
      exec nvim --headless -c 'lua vim.cmd("VimtexInverseSearch " .. vim.env.SYNCTEX_LINE .. " " .. vim.fn.fnameescape(vim.env.SYNCTEX_FILE))'
    '';
  };

  # mupdf's JS engine does the annotation / redaction / text-search work
  annotJs = ../scripts/dots-pdf-annot.js;

  # OCR: the `tesseract` on PATH and dots-pdf's ocrmypdf share one build with
  # just these languages, where the default carries ~1 GiB of data for every
  # language. osd is the page-orientation model (`ocrmypdf --rotate-pages`).
  # These two names shadow pkgs' inside the `with pkgs` lists below.
  tesseract = pkgs.tesseract.override {
    enableLanguages = [
      "eng"
      "swe"
      "ara"
      "fra"
      "deu"
      "osd"
    ];
  };
  ocrmypdf = (pkgs.ocrmypdf.override { inherit tesseract; }).overridePythonAttrs {
    # Upstream tests already run on pkgs.ocrmypdf in Hydra; re-running ~2,700
    # OCR tests just for a trimmed tessdata set takes ~20 min and flakes with
    # tesseract timeouts under concurrent builds.
    doCheck = false;
  };

  dotsPdfsign = pkgs.writeShellApplication {
    name = "dots-pdfsign";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      imagemagick
      mupdf
      openssl
      poppler-utils
      pyhanko-cli
    ];
    text = ''
      export DOTS_PDF_JS=${annotJs}
      exec ${pkgs.dots-cli}/bin/dots-cli dots-pdfsign "$@"
    '';
  };

  dotsPdf = pkgs.writeShellApplication {
    name = "dots-pdf";
    runtimeInputs = with pkgs; [
      coreutils
      diffutils
      exiftool
      gawk
      ghostscript
      img2pdf
      mupdf
      ocrmypdf
      pdfcpu
      pdfgrep
      poppler-utils
      pyhanko-cli
      qpdf
      util-linux
    ];
    text = ''
      export DOTS_PDF_JS=${annotJs}
      exec ${pkgs.dots-cli}/bin/dots-cli dots-pdf "$@"
    '';
  };
in
{
  home.packages = with pkgs; [

    texliveMedium
    texlab

    typst
    tinymist
    typstyle

    poppler-utils
    qpdf
    tesseract

    nvimSynctex

    # PDF workbench — driven from Neovim via :Pdf (config/nvim/lua/pdf)
    dotsPdf
    dotsPdfsign
    xournalpp # freehand ink, drawn signatures
    pdfarranger # drag-and-drop page organiser
  ];

  programs.zathura = {
    enable = true;

    package = pkgs.zathura;

    options = {
      selection-clipboard = "clipboard";
      adjust-open = "best-fit";
      statusbar-home-tilde = true;
      window-title-basename = true;
      database = "sqlite";
      synctex = true;
      scroll-step = 80;
      smooth-scroll = true;

      default-bg = base00;
      default-fg = base05;
      statusbar-bg = base01;
      statusbar-fg = base04;
      inputbar-bg = base02;
      inputbar-fg = base05;
      notification-bg = base01;
      notification-fg = base05;
      notification-error-bg = pink;
      notification-error-fg = base00;
      notification-warning-bg = purple;
      notification-warning-fg = base00;
      completion-bg = base01;
      completion-fg = base05;
      completion-highlight-bg = blue;
      completion-highlight-fg = base00;
      highlight-color = purple;
      highlight-active-color = blue;
      index-bg = base00;
      index-fg = base05;
      index-active-bg = blue;
      index-active-fg = base00;

      recolor = true;
      recolor-lightcolor = base00;
      recolor-darkcolor = base05;
      recolor-keephue = true;
      recolor-reverse-video = true;
    };

    mappings = {
      "<C-r>" = "recolor";
      "u" = "scroll half-up";
      "d" = "scroll half-down";
      "D" = "toggle_page_mode";
      "r" = "reload";
      "R" = "rotate";
    };

    extraConfig = ''
      set font "FiraCode Nerd Font 11"
      set synctex-editor-command "nvim-synctex %{line} %{input}"
      include ${config.xdg.stateHome}/dots/theme/zathura
    '';
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications =
      lib.genAttrs [
        "video/mp4"
        "video/mpeg"
        "video/quicktime"
        "video/webm"
        "video/x-flv"
        "video/x-matroska"
        "video/x-msvideo"
        "audio/flac"
        "audio/mpeg"
        "audio/x-vorbis+ogg"
      ] (_: [ "mpv.desktop" ])
      // {
        "application/pdf" = [ "org.pwmt.zathura.desktop" ];
        "application/postscript" = [ "org.pwmt.zathura.desktop" ];
        "application/epub+zip" = [ "org.pwmt.zathura.desktop" ];
        "application/x-pdf" = [ "org.pwmt.zathura.desktop" ];

        "x-scheme-handler/http" = [ "zen-beta.desktop" ];
        "x-scheme-handler/https" = [ "zen-beta.desktop" ];
        "text/html" = [ "zen-beta.desktop" ];
        "x-scheme-handler/discord" = [ "discord.desktop" ];
      };
  };

  xdg.configFile."mimeapps.list".force = true;

  home.file.".latexmkrc".text = ''
    $pdf_mode = 1;
    $postscript_mode = 0;
    $dvi_mode = 0;
    $pdflatex = 'pdflatex -synctex=1 -interaction=nonstopmode -file-line-error %O %S';
    $out_dir = 'build';
    $aux_dir = 'build';
    $clean_ext = 'synctex.gz bbl run.xml';
  '';
}
