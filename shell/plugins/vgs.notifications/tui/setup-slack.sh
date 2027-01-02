#!/usr/bin/env bash
# setup-slack.sh ACCOUNT LABEL: the guide one workspace's Create Slack app
# opens, ACCOUNT its `slack:<team id>` key account and LABEL its name as
# the Settings row reads it, both from the published row
# (PluginLogic.statusActionRequest). The public app manifest contains no
# credential. Only the workspace's masked field in Settings takes the
# installed app's token, through the core.
set -euo pipefail
if [[ $# -ne 2 || ! $1 =~ ^slack:[A-Za-z0-9]{1,32}$ || -z $2 || $2 == *[[:cntrl:]]* ]]; then
  printf 'slack-setup: args=invalid\nWant a slack:<team id> account and its workspace name.\n' >&2
  exit 64
fi
slack_workspace="$2"
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
slack_manifest="$(dirname -- "${BASH_SOURCE[0]}")/../slack-app.json"
slack_url=""

slack_prepare_url() {
  # Slack's documented sharing link fills app creation from the public manifest.
  slack_url="$(node -p "'https://api.slack.com/apps?new_app=1&manifest_json=' + encodeURIComponent(require('node:fs').readFileSync(process.argv[1], 'utf8'))" "$slack_manifest" 2>/dev/null)"
}

slack_open_browser() {
  # The foreground opener shares the terminal's Ctrl+C; Bash runs the
  # cancellation trap after that child ends, before the next guide view.
  xdg-open "$slack_url" >/dev/null 2>&1
}

slack_header() {
  vgs_tui_clear
  vgs_tui_header 'Create Slack app' "$slack_workspace" "This gives you the key that shows the photos of senders in $slack_workspace."
}

slack_steps() {
  vgs_tui_step '1. Choose the workspace'
  vgs_tui_text "Sign in if asked. Select $slack_workspace."
  vgs_tui_step '2. Create the app'
  vgs_tui_text 'Review the requested permissions, then press Create.'
  vgs_tui_step '3. Install the app'
  vgs_tui_text 'Open OAuth & Permissions. Press Install to Workspace and allow access.'
  vgs_tui_step '4. Copy the token'
  vgs_tui_text "Copy the User OAuth Token for $slack_workspace, not the Bot User OAuth Token. This is the key."
  vgs_tui_step '5. Save it in Notifications'
  vgs_tui_text "Go back to Notifications. Paste the key beside $slack_workspace and choose Save."
}

slack_state=intro
trap 'slack_state=cancelled' INT TERM HUP
while :; do
  slack_header
  case "$slack_state" in
    intro)
      vgs_tui_text "VGS fills in the details. You allow the app for $slack_workspace in your browser. It can read photos, workspace details and emoji, but no messages and no channels. Then copy the User OAuth Token and paste it in Notifications."
      slack_action="$(vgs_tui_choose -- 'Open Slack' 'Cancel')" || slack_action=Cancel
      ;;
    opening)
      vgs_tui_text 'Opening Slack in your browser…'
      if [[ -z $slack_url ]] && ! slack_prepare_url; then
        [[ $slack_state == cancelled ]] || slack_state=prepare-failed
      elif [[ $slack_state != cancelled ]]; then
        if slack_open_browser; then
          [[ $slack_state == cancelled ]] || slack_state=steps
        else
          [[ $slack_state == cancelled ]] || slack_state=open-failed
        fi
      fi
      continue
      ;;
    steps)
      slack_steps
      slack_action="$(vgs_tui_choose -- 'Return to Notifications' 'Open Slack again' 'An administrator must approve the app' 'Cancel')" || slack_action=Cancel
      ;;
    open-failed)
      vgs_tui_text 'VGS could not open Slack in your browser. Check your default browser, then choose Retry opening.'
      slack_action="$(vgs_tui_choose -- 'Retry opening' 'Continue in browser' 'Cancel')" || slack_action=Cancel
      ;;
    prepare-failed)
      vgs_tui_text 'VGS could not prepare the Slack app page. Close this guide and try again.'
      slack_action="$(vgs_tui_choose -- 'Close')" || slack_action=Cancel
      ;;
    approval)
      vgs_tui_text "An administrator of $slack_workspace must allow this app. Ask them, then open these steps again. Your saved key has not changed."
      slack_action="$(vgs_tui_choose -- 'Back to steps' 'Return to Notifications')" || slack_action=Cancel
      ;;
    return)
      vgs_tui_text "In Notifications, paste the key beside $slack_workspace and choose Save. VGS keeps it in your keyring."
      slack_action="$(vgs_tui_choose -- 'Close')" || slack_action=Cancel
      ;;
    cancelled)
      vgs_tui_cancelled 'Setup cancelled. Your saved keys have not changed.'
      exit 130
      ;;
    *)
      printf 'slack-setup: state=unexpected\n' >&2
      exit 1
      ;;
  esac
  case "$slack_action" in
    'Open Slack'|'Open Slack again'|'Retry opening') slack_state=opening ;;
    'Continue in browser'|'Back to steps') slack_state=steps ;;
    'An administrator must approve the app') slack_state=approval ;;
    'Return to Notifications') slack_state=return ;;
    Cancel) slack_state=cancelled ;;
    Close)
      [[ $slack_state != prepare-failed ]] || exit 69
      exit 0
      ;;
    *)
      printf 'slack-setup: choice=unexpected\n' >&2
      exit 1
      ;;
  esac
done
