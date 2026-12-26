# Clearstem (https://github.com/aurora-silicon/clearstem):
# CoreText-inspired typography & linear-light text rendering for Linux.
#
# Patches FreeType (native TrueType stem darkening), Cairo (polarity-aware
# linear-light/perceptual glyph coverage LUT), and GTK4 (GSK GPU shader), then
# swaps them in via system.replaceDependencies.replacements so only those three
# libraries build locally and the rest of the desktop stays binary-cached.
# All three patches are strictly opt-in via environment variables: setting
# dots.clearstem.preset = "stock" (or unsetting CLEARSTEM_MODE) reverts to
# 100% upstream behavior at runtime.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dots.clearstem;

  clearstemSrc = pkgs.fetchFromGitHub {
    owner = "aurora-silicon";
    repo = "clearstem";
    rev = "cb3bc57f5ca024c7bbb0574522dbabf03642fa62";
    hash = "sha256-sYhi6tqullEUsKFOhmh/6KdlpuaADAA3nU3nT6BMwFI=";
  };

  ftDarkenDefault = lib.concatStringsSep " " [
    "cff:no-stem-darkening=0"
    "type1:no-stem-darkening=0"
    "t1cid:no-stem-darkening=0"
    "autofitter:no-stem-darkening=0"
    "truetype:no-stem-darkening=0"
    "cff:darkening-parameters=500,325,1000,250,1667,200,2333,0"
    "autofitter:darkening-parameters=500,325,1000,250,1667,200,2333,0"
    "truetype:darkening-parameters=500,325,1000,250,1667,200,2333,0"
  ];

  ftDarkenRetina = lib.concatStringsSep " " [
    "cff:no-stem-darkening=0"
    "type1:no-stem-darkening=0"
    "t1cid:no-stem-darkening=0"
    "autofitter:no-stem-darkening=0"
    "truetype:no-stem-darkening=0"
    "cff:darkening-parameters=500,250,1000,175,1667,125,2333,0"
    "autofitter:darkening-parameters=500,250,1000,175,1667,125,2333,0"
    "truetype:darkening-parameters=500,250,1000,175,1667,125,2333,0"
  ];

  ftDarkenOff = lib.concatStringsSep " " [
    "cff:no-stem-darkening=1"
    "type1:no-stem-darkening=1"
    "t1cid:no-stem-darkening=1"
    "autofitter:no-stem-darkening=1"
    "truetype:no-stem-darkening=1"
  ];

  presets = {
    coretext = {
      mode = "coretext";
      darken = "1.0";
      gamma = "linear:1.8,0.25";
      ftProps = ftDarkenDefault;
    };
    oled = {
      mode = "oled";
      darken = "1.0";
      gamma = "1.45,0.90";
      ftProps = ftDarkenDefault;
    };
    accurate = {
      mode = "accurate";
      darken = "0";
      gamma = "linear:srgb,0.0";
      ftProps = ftDarkenOff;
    };
    retina = {
      mode = "retina";
      darken = "0.6";
      gamma = "1.35,0.92";
      ftProps = ftDarkenRetina;
    };
    stock = {
      mode = "stock";
      darken = "0";
      gamma = "0";
      ftProps = ftDarkenOff;
    };
  };

  p = presets.${cfg.preset};

  freetypePatched = pkgs.freetype.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      "${clearstemSrc}/patches/freetype2/0004-clearstem-stem-darkening-and-gamma.patch"
    ];
  });

  cairoPatched = pkgs.cairo.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      "${clearstemSrc}/patches/cairo/0001-clearstem-polarity-linear-glyph-gamma.patch"
    ];
  });

  gtk4Patched = pkgs.gtk4.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      "${clearstemSrc}/patches/gtk4/0001-clearstem-gsk-polarity-text-gamma.patch"
    ];
  });
in
{
  options.dots.clearstem = {
    enable = lib.mkEnableOption "Clearstem macOS-style text rendering (FreeType stem darkening + Cairo/GTK4 linear-light glyph blending)";

    preset = lib.mkOption {
      type = lib.types.enum [
        "coretext"
        "oled"
        "accurate"
        "retina"
        "stock"
      ];
      default = "coretext";
      description = ''
        Clearstem rendering preset:
        - coretext: Skia/CoreText-like linear-light (gamma 1.8, contrast 0.25) + auto-tapering stem darkening.
        - oled: Perceptual contrast (1.45 dark-on-light, 0.90 light-on-dark anti-bloom) + stem darkening.
        - accurate: IEC 61966-2-1 linear-light approximation with no stem darkening.
        - retina: Lighter stem darkening for 2x integer Retina panels.
        - stock: Upstream FreeType/Cairo/GTK4 behavior at runtime.
      '';
    };

    hintless = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Configure Fontconfig for unhinted (hintnone) grayscale AA without overriding chosen font families.";
    };
  };

  config = lib.mkIf cfg.enable {
    system.replaceDependencies.replacements = [
      {
        oldDependency = pkgs.freetype;
        newDependency = freetypePatched;
      }
      {
        oldDependency = pkgs.cairo;
        newDependency = cairoPatched;
      }
      {
        oldDependency = pkgs.gtk4;
        newDependency = gtk4Patched;
      }
    ];

    environment.sessionVariables = {
      FREETYPE_PROPERTIES = p.ftProps;
      CLEARSTEM_MODE = p.mode;
      CLEARSTEM_DARKEN = p.darken;
      # Keep FreeType's own grayscale gamma at identity so Skia (Chromium/Electron)
      # and GPU terminals never double-gamma.
      CLEARSTEM_FT_GAMMA = "1.0";
      CLEARSTEM_CAIRO_GAMMA = p.gamma;
      CLEARSTEM_GTK_GAMMA = p.gamma;
      # Switch Qt6 Quick / Quickshell off blurry signed distance fields to native
      # FreeType outlines and preserve exact scaling.
      QML_DISABLE_DISTANCEFIELD = "1";
      QT_SCALE_FACTOR_ROUNDING_POLICY = "PassThrough";
    };

    fonts.fontconfig = lib.mkIf cfg.hintless {
      antialias = true;
      hinting = {
        enable = false;
        style = "none";
        autohint = false;
      };
      subpixel = {
        rgba = "none";
        lcdfilter = "none";
      };
      localConf = ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
          <match target="font">
            <edit name="embeddedbitmap" mode="assign"><bool>false</bool></edit>
          </match>
        </fontconfig>
      '';
    };
  };
}
