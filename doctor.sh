#!/bin/bash
# Health check. Usage: ./doctor.sh QUEUE
exec "$(cd "$(dirname "$0")" && pwd)/bin/printer-doctor" "$@"
