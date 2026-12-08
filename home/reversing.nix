# Reverse engineering on the desktop: direct typed packages (no tryEval lookup)
# plus a radare2 config whose colours follow themectl.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  patchelf015 = pkgs.patchelf.overrideAttrs (_: {
    version = "0.15.2";
    src = pkgs.fetchurl {
      url = "https://github.com/NixOS/patchelf/releases/download/0.15.2/patchelf-0.15.2.tar.bz2";
      hash = "sha256-F3RfVkFZyOIo/EEtplogSLhGxLa0Igt3y/IkFuAvLXw=";
    };
    doCheck = false;
  });

  ida = pkgs.ida-free.overrideAttrs (
    final: prev: {
      version = "9.4";
      runtimeDependencies = prev.runtimeDependencies ++ [ pkgs.libxtst ];
      nativeBuildInputs = [ patchelf015 ] ++ (prev.nativeBuildInputs or [ ]);
      preFixup = (prev.preFixup or "") + ''
        export PATH=${patchelf015}/bin:$PATH
      '';
      src = pkgs.requireFile {
        name = "ida-free-pc_94_x64linux.run";
        url = "https://my.hex-rays.com/dashboard/download-center/installers/release/${final.version}/ida-free";
        hash = "sha256-cbrrP7xElqMMm7Rd8Ikfg2ibmEAJ+S2GID3aKhVJq/g=";
      };
    }
  );
in
{
  home.packages = with pkgs; [
    ghidra-bin
    ida
    (rizin.withPlugins (
      ps: with ps; [
        rz-ghidra
        jsdec
        sigdb
      ]
    ))
    radare2
    iaito
    gdb
    gef
    imhex
    binwalk
    yara
    upx
    patchelf
    elfutils
    rr
    ltrace
    strace
    lldb
    detect-it-easy
    file
    (lib.lowPrio python3Packages.pwntools)
    python3Packages.ropgadget
    one_gadget
    checksec
    aflplusplus
    honggfuzz
    radamsa
    qemu
  ];

  xdg.dataFile."dots/gcroots/ida-free-installer".source = ida.src;

  home.file.".radare2rc".text = ''
    e cfg.fortunes = false
    e scr.color = 3
    e scr.utf8 = true
    e scr.utf8.curvy = true
    e scr.wheel = true
    e asm.describe = false
    e asm.bytes = false
    e bin.relocs.apply = true
    e scr.hist.save = true
    # palette rendered by themectl (config/themes/_templates/radare2.in)
    . ${config.xdg.stateHome}/dots/theme/radare2
  '';
}
