{ pkgs, ... }: {
  # Optional single-board USB device mode with the hardware-tested ECM link.
  # Failure must not block boot, serial console or Ethernet. The host can
  # assign its USB interface .100 or use the interface-local DHCP range.
  networking.interfaces.usb0 = {
    useDHCP = false;
    ipv4.addresses = [{ address = "192.168.55.1"; prefixLength = 24; }];
  };
  # Give the directly connected host its usual 192.168.55.100/24 address;
  # provide no route or DNS and bind solely to usb0, not the LAN.
  services.dnsmasq = {
    enable = true;
    resolveLocalQueries = false;
    settings = {
      interface = "usb0";
      bind-dynamic = true;
      port = 0;
      dhcp-range = "192.168.55.100,192.168.55.110,255.255.255.0,1h";
      dhcp-option = [ "3" "6" ];
    };
  };
  networking.firewall.interfaces.usb0.allowedUDPPorts = [ 67 ];
  systemd.services.nano-usb-gadget = {
    description = "Nano micro-USB ECM network gadget (experimental)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-modules-load.service" ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
    path = [ pkgs.kmod pkgs.coreutils pkgs.util-linux pkgs.iproute2 ];
    script = ''
      modprobe libcomposite || true
      mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
      udc="$(ls /sys/class/udc | head -n1)"
      if [ -z "$udc" ]; then echo "No USB UDC; using physical Ethernet/console"; exit 0; fi
      g=/sys/kernel/config/usb_gadget/nano-nixos
      mkdir -p "$g"
      cd "$g"
      if [ -s UDC ] && [ -n "$(cat UDC)" ]; then exit 0; fi
      # Use Linux Foundation's conventional USB Ethernet gadget defaults.
      echo 0x1d6b > idVendor
      echo 0x0104 > idProduct
      mkdir -p strings/0x409 configs/c.1/strings/0x409 functions/ecm.usb0
      echo NixOS > strings/0x409/manufacturer
      echo 'Jetson Nano NixOS ECM' > strings/0x409/product
      echo 'ECM' > configs/c.1/strings/0x409/configuration
      echo 02:4e:41:4e:4f:01 > functions/ecm.usb0/dev_addr
      echo 02:4e:41:4e:4f:02 > functions/ecm.usb0/host_addr
      [ -e configs/c.1/ecm.usb0 ] || ln -s functions/ecm.usb0 configs/c.1/ecm.usb0
      echo "$udc" > UDC
      ip link set usb0 up
      ip address replace 192.168.55.1/24 dev usb0
    '';
  };
}
