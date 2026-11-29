{
  pkgs,
  username,
  ...
}:

{

  virtualisation.libvirtd = {
    enable = true;

    onBoot = "ignore";
    onShutdown = "shutdown";

    qemu = {
      package = pkgs.qemu_kvm;

      runAsRoot = false;

      swtpm.enable = true;

      vhostUserPackages = [ pkgs.virtiofsd ];
    };
  };

  users.users.${username}.extraGroups = [ "kvm" ];

  programs.virt-manager.enable = true;

  virtualisation.spiceUSBRedirection.enable = true;

  environment.systemPackages = with pkgs; [
    virt-viewer
    spice-gtk
    virtio-win

    qemu

    OVMF
    swtpm
  ];

  systemd.tmpfiles.rules = [
    # Sticky bit + no world traverse; explicit ACLs grant qemu-libvirtd and kvm traverse
    "d /var/lib/libvirt/images 1770 root libvirtd -"
    "a+ /var/lib/libvirt/images - - - - u:${username}:rwx,u:qemu-libvirtd:x,g:kvm:x"
    "d /var/lib/libvirt/isos 0770 ${username} libvirtd -"
    "a+ /var/lib/libvirt/isos - - - - u:qemu-libvirtd:rx,g:kvm:x"
  ];

  networking.firewall.interfaces.virbr0 = {
    allowedUDPPorts = [
      53
      67
    ];
    allowedTCPPorts = [ 53 ];
  };

}
