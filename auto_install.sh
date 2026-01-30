#!/bin/bash
# =============================================================================
# Enhanced Ralph Auto-Installer for Claude Code
# =============================================================================
# This script is designed to be executed by Claude Code when a user provides
# the one-link installation URL.
# =============================================================================

set -e

# --- Step 1: Clone the Repository ---
echo "Cloning the Enhanced Ralph repository..."
git clone https://github.com/kimhons/enhanced-ralph-claude-code.git /home/ubuntu/enhanced-ralph-claude-code

# --- Step 2: Run the Installer ---
echo "Running the installation script..."
cd /home/ubuntu/enhanced-ralph-claude-code
sudo ./install.sh

# --- Step 3: Confirmation ---
echo ""
echo "==============================================================="
echo "  Enhanced Ralph has been successfully installed!"
echo "==============================================================="
echo ""
echo "You can now use the following commands to get started:"
echo ""
echo "  ralph init my-new-app  (for new projects)"
echo "  ralph fix              (for existing projects)"
echo ""
