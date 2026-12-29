#!/usr/bin/env bash
set -euo pipefail
systemctl enable pithos-usb-install.service
systemctl enable pithos-usb-install-smoke.service
systemctl set-default multi-user.target
