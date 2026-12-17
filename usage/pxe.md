# DHCP + TFTP (dnsmasq)
sd apt install dnsmasq
service: dnsmasq.service (disabled at boot; started on demand via start-ipxe-iscsi-server)
config: /etc/dnsmasq.d/ipxe.conf (port=0 disables DNS, interface + bind-dynamic, built-in TFTP)
files: /srv/tftp
test config: sd dnsmasq --test
debug client: sd apt install tftp-hpa
