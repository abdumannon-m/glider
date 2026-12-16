#!/bin/bash
# Saves your API keys in the macOS Keychain for the benchmark. Typing is hidden; nothing is printed.
# Press Return on an empty line to skip a provider.
for name in anthropic openai elevenlabs; do
  read -r -s -p "$name key (Return to skip): " key; echo
  if [ -n "$key" ]; then
    security add-generic-password -U -s "glider.bench.$name" -a "$USER" -w "$key" && echo "  saved"
  fi
done
unset key
