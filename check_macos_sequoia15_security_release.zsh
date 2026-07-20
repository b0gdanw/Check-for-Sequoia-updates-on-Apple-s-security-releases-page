#!/bin/zsh
# Created by OpenAI Codex 5.5 based on b0gdanw's prompts 

set -euo pipefail

PATH="/usr/bin:/bin:/usr/sbin:/sbin"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "$0")"
URL="${SEQUOIA15_URL:-https://support.apple.com/en-us/100100}"
LABEL="${SEQUOIA15_LAUNCHD_LABEL:-com.local.macos-sequoia15-watch}"
DEFAULT_HOUR="${SEQUOIA15_HOUR:-9}"
DEFAULT_MINUTE="${SEQUOIA15_MINUTE:-0}"
DEFAULT_RETRY_INTERVAL_SECONDS="${SEQUOIA15_RETRY_INTERVAL_SECONDS:-3600}"
STATE_DIR="${SEQUOIA15_STATE_DIR:-$HOME/Library/Application Support/macos-sequoia15-watch}"
STATE_FILE="$STATE_DIR/seen_entries.txt"
LAST_SUCCESS_FILE="$STATE_DIR/last_success_date"
LOG_FILE="${SEQUOIA15_LOG_FILE:-$HOME/Library/Logs/macos-sequoia15-watch.log}"
NOTIFY="1"

usage() {
  cat <<EOF
Usage:
  $0 [--check] [--no-notify]
  $0 --print-current
  $0 --install [--hour HOUR] [--minute MINUTE] [--retry-interval SECONDS]
  $0 --uninstall

Checks Apple's security releases page for new "macOS Sequoia 15" entries.
The first check initializes the baseline and does not alert.
Installed LaunchAgents retry periodically after failures until one check succeeds.
EOF
}

log() {
  local ts log_dir
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  log_dir="$(dirname "$LOG_FILE")"
  mkdir -p "$log_dir"
  printf '[%s] %s\n' "$ts" "$*" | tee -a "$LOG_FILE"
}

notify() {
  local title="$1"
  local message="$2"

  if [[ "$NOTIFY" != "1" ]]; then
    return 0
  fi

  /usr/bin/osascript - "$title" "$message" <<'APPLESCRIPT' >/dev/null 2>&1 || true
on run argv
  display notification (item 2 of argv) with title (item 1 of argv)
end run
APPLESCRIPT
}

fetch_current_entries() {
  /usr/bin/curl -fsSL --compressed --connect-timeout 15 --max-time 60 "$URL" |
    /usr/bin/perl -0ne '
      sub clean_text {
        my ($s) = @_;
        $s =~ s/<script\b.*?<\/script>/ /gis;
        $s =~ s/<style\b.*?<\/style>/ /gis;
        $s =~ s/<[^>]+>/ /g;
        $s =~ s/&nbsp;|&#160;/ /gi;
        $s =~ s/&amp;/&/gi;
        $s =~ s/&quot;/"/gi;
        $s =~ s/&apos;/'"'"'/gi;
        $s =~ s/&lt;/</gi;
        $s =~ s/&gt;/>/gi;
        $s =~ s/&#x([0-9a-fA-F]+);/chr(hex($1))/eg;
        $s =~ s/&#([0-9]+);/chr($1)/eg;
        $s =~ s/\s+/ /g;
        $s =~ s/^\s+|\s+$//g;
        return $s;
      }

      my %seen;
      while (/<tr\b[^>]*>(.*?)<\/tr>/gis) {
        my $row = $1;
        next unless $row =~ /<td\b[^>]*>(.*?)<\/td>/is;

        my $title = clean_text($1);
        next unless $title =~ /\b(macOS Sequoia 15(?:\.[0-9]+)*)\b/;

        my $entry = $1;
        print "$entry\n" unless $seen{$entry}++;
      }
    '
}

join_file_lines() {
  /usr/bin/awk '
    {
      if (out != "") {
        out = out ", "
      }
      out = out $0
    }
    END {
      print out
    }
  ' "$1"
}

validate_time() {
  local hour="$1"
  local minute="$2"

  if ! [[ "$hour" =~ ^[0-9]+$ ]] || (( hour < 0 || hour > 23 )); then
    echo "Hour must be an integer from 0 to 23." >&2
    exit 1
  fi

  if ! [[ "$minute" =~ ^[0-9]+$ ]] || (( minute < 0 || minute > 59 )); then
    echo "Minute must be an integer from 0 to 59." >&2
    exit 1
  fi
}

validate_positive_integer() {
  local name="$1"
  local value="$2"

  if ! [[ "$value" =~ ^[0-9]+$ ]] || (( value < 1 )); then
    echo "$name must be a positive integer." >&2
    exit 1
  fi
}

format_time() {
  local hour="$1"
  local minute="$2"

  /usr/bin/printf '%02d:%02d' "$(( 10#$hour ))" "$(( 10#$minute ))"
}

xml_escape_value() {
  /usr/bin/printf '%s\n' "$1" | xml_escape
}

xml_escape() {
  /usr/bin/perl -pe 's/&/&amp;/g; s/</&lt;/g; s/>/&gt;/g; s/"/&quot;/g; s/'"'"'/&apos;/g;'
}

install_launch_agent() {
  local hour="$1"
  local minute="$2"
  local retry_interval="$3"
  local plist_dir="$HOME/Library/LaunchAgents"
  local plist_path="$plist_dir/$LABEL.plist"
  local label_xml script_path_xml working_dir_xml stdout_xml stderr_xml not_before_xml
  local uid

  validate_time "$hour" "$minute"
  validate_positive_integer "Retry interval" "$retry_interval"

  label_xml="$(xml_escape_value "$LABEL")"
  script_path_xml="$(xml_escape_value "$SCRIPT_PATH")"
  working_dir_xml="$(xml_escape_value "$SCRIPT_DIR")"
  stdout_xml="$(xml_escape_value "$HOME/Library/Logs/$LABEL.out.log")"
  stderr_xml="$(xml_escape_value "$HOME/Library/Logs/$LABEL.err.log")"
  not_before_xml="$(format_time "$hour" "$minute" | xml_escape)"
  uid="$(id -u)"

  mkdir -p "$plist_dir" "$HOME/Library/Logs" "$STATE_DIR"

  cat > "$plist_path" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label_xml</string>

  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>$script_path_xml</string>
    <string>--check</string>
    <string>--not-before</string>
    <string>$not_before_xml</string>
  </array>

  <key>WorkingDirectory</key>
  <string>$working_dir_xml</string>

  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key>
    <integer>$hour</integer>
    <key>Minute</key>
    <integer>$minute</integer>
  </dict>

  <key>StartInterval</key>
  <integer>$retry_interval</integer>

  <key>RunAtLoad</key>
  <true/>

  <key>StandardOutPath</key>
  <string>$stdout_xml</string>

  <key>StandardErrorPath</key>
  <string>$stderr_xml</string>
</dict>
</plist>
PLIST

  /usr/bin/plutil -lint "$plist_path" >/dev/null
  /bin/launchctl bootout "gui/$uid" "$plist_path" >/dev/null 2>&1 || true
  /bin/launchctl bootstrap "gui/$uid" "$plist_path"
  /bin/launchctl enable "gui/$uid/$LABEL"

  echo "Installed daily LaunchAgent:"
  echo "  $plist_path"
  echo "Schedule: $(format_time "$hour" "$minute") every day"
  echo "Retry interval after failures: $retry_interval seconds"
}

uninstall_launch_agent() {
  local plist_path="$HOME/Library/LaunchAgents/$LABEL.plist"
  local uid
  uid="$(id -u)"

  /bin/launchctl bootout "gui/$uid" "$plist_path" >/dev/null 2>&1 || true
  rm -f "$plist_path"

  echo "Removed LaunchAgent:"
  echo "  $plist_path"
}

print_current_entries() {
  fetch_current_entries
}

record_successful_check() {
  local today="$1"

  printf '%s\n' "$today" > "$LAST_SUCCESS_FILE"
}

already_checked_successfully_today() {
  local today="$1"

  [[ -f "$LAST_SUCCESS_FILE" ]] && [[ "$(cat "$LAST_SUCCESS_FILE")" == "$today" ]]
}

before_not_before_time() {
  local hour="$1"
  local minute="$2"
  local now_hour now_minute now_minutes target_minutes

  [[ -z "$hour" ]] && return 1

  now_hour="$(date '+%H')"
  now_minute="$(date '+%M')"
  now_minutes=$(( 10#$now_hour * 60 + 10#$now_minute ))
  target_minutes=$(( 10#$hour * 60 + 10#$minute ))

  (( now_minutes < target_minutes ))
}

check_for_new_entries() {
  local not_before_hour="${1:-}"
  local not_before_minute="${2:-}"
  local current_file new_file current_count new_count new_entries grep_status today
  current_file="$(mktemp "${TMPDIR:-/tmp}/sequoia15-current.XXXXXX")"
  new_file="$(mktemp "${TMPDIR:-/tmp}/sequoia15-new.XXXXXX")"
  trap "rm -f '$current_file' '$new_file'" EXIT

  mkdir -p "$STATE_DIR"
  today="$(date '+%Y-%m-%d')"

  if already_checked_successfully_today "$today"; then
    log "Skipping check; already completed successfully today."
    exit 0
  fi

  if before_not_before_time "$not_before_hour" "$not_before_minute"; then
    log "Skipping check before scheduled time $(format_time "$not_before_hour" "$not_before_minute")."
    exit 0
  fi

  if ! fetch_current_entries > "$current_file"; then
    log "ERROR: Could not fetch $URL"
    exit 1
  fi

  current_count="$(wc -l < "$current_file" | tr -d ' ')"
  if (( current_count == 0 )); then
    log "ERROR: No macOS Sequoia 15 entries found. The Apple page structure may have changed."
    exit 2
  fi

  if [[ ! -f "$STATE_FILE" ]]; then
    cp "$current_file" "$STATE_FILE"
    record_successful_check "$today"
    log "Initialized baseline with $current_count macOS Sequoia 15 entries. No alert sent."
    exit 0
  fi

  set +e
  grep -Fvx -f "$STATE_FILE" "$current_file" > "$new_file"
  grep_status=$?
  set -e

  if (( grep_status > 1 )); then
    log "ERROR: Could not compare current entries with $STATE_FILE"
    exit 1
  fi

  new_count="$(wc -l < "$new_file" | tr -d ' ')"
  if (( new_count > 0 )); then
    cp "$current_file" "$STATE_FILE"
    record_successful_check "$today"
    new_entries="$(join_file_lines "$new_file")"
    log "New macOS Sequoia 15 entry found: $new_entries"
    notify "New macOS Sequoia 15 entry" "$new_entries"
  else
    record_successful_check "$today"
    log "No new macOS Sequoia 15 entries. Checked $current_count known entries."
  fi
}

action="check"
hour="$DEFAULT_HOUR"
minute="$DEFAULT_MINUTE"
retry_interval="$DEFAULT_RETRY_INTERVAL_SECONDS"
not_before_hour=""
not_before_minute=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check)
      action="check"
      shift
      ;;
    --print-current)
      action="print-current"
      shift
      ;;
    --install)
      action="install"
      shift
      ;;
    --uninstall)
      action="uninstall"
      shift
      ;;
    --hour)
      hour="${2:-}"
      shift 2
      ;;
    --minute)
      minute="${2:-}"
      shift 2
      ;;
    --retry-interval)
      retry_interval="${2:-}"
      shift 2
      ;;
    --not-before)
      if [[ "${2:-}" != *:* ]]; then
        echo "--not-before must use HH:MM format." >&2
        exit 1
      fi
      not_before_hour="${2%%:*}"
      not_before_minute="${2##*:}"
      validate_time "$not_before_hour" "$not_before_minute"
      shift 2
      ;;
    --no-notify)
      NOTIFY="0"
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "$action" in
  check)
    check_for_new_entries "$not_before_hour" "$not_before_minute"
    ;;
  print-current)
    print_current_entries
    ;;
  install)
    install_launch_agent "$hour" "$minute" "$retry_interval"
    ;;
  uninstall)
    uninstall_launch_agent
    ;;
esac
