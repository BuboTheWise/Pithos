#!/usr/bin/env bash
set -euo pipefail
systemctl enable pithos-usb-install.service
systemctl enable pithos-usb-install-smoke.service
systemctl mask systemd-firstboot.service
systemctl mask serial-getty@ttyS0.service
systemctl set-default multi-user.target
