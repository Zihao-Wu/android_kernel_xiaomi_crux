#!/bin/sh
systemctl daemon-reload
systemctl enable docker.service
echo "=== enabled ==="
systemctl is-enabled docker.service
