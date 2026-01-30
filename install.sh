#!/bin/bash
# Installer for the Enhanced Ralph System CLI

set -e

# Colors
GREEN=\'\033[0;32m\'
BLUE=\'\033[0;34m\'
NC=\'\033[0m\'

INSTALL_DIR="/usr/local/bin"

echo -e "${BLUE}Installing Enhanced Ralph System CLI...${NC}"

# Get the directory of this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Create symlinks
for tool in ralph ralph-init ralph-fix; do
    if [ -f "$SCRIPT_DIR/bin/$tool" ]; then
        echo "Installing $tool to $INSTALL_DIR..."
        sudo ln -sf "$SCRIPT_DIR/bin/$tool" "$INSTALL_DIR/$tool"
    fi
done

echo -e "${GREEN}Installation complete!${NC}"
echo ""
echo "You can now use the following commands from anywhere:"
echo "  ralph init <project-name>"
echo "  ralph fix"
echo "  ralph run"
echo "  ralph status"
echo "  ralph prd"
