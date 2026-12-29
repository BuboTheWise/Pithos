#!/usr/bin/env bash
set -euo pipefail
systemctl enable pithos-usb-install.service
systemctl set-default multi-user.target
