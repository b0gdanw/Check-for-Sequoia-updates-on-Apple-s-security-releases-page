# Check for Sequoia updates on Apple's security releases page
Script created by OpenAI Codex 5.5 based on b0gdanw's prompts

Checks Apple’s security releases page (https://support.apple.com/en-us/100100) for new “macOS Sequoia 15” entries.

The first check initialises the baseline and does not alert.

The installed LaunchAgent checks daily and periodically after failures until one check succeeds.

Download into /Applications

```curl -L -o /Applications/check_macos_sequoia15_security_release.zsh https://raw.githubusercontent.com/b0gdanw/Check-for-Sequoia-updates-on-Apple-s-security-releases-page/main/check_macos_sequoia15_security_release.zsh```

(it can be downloaded and run from any location, but can’t be moved after installation)

Make the script executable:

```chmod +x /Applications/check_macos_sequoia15_security_release.zsh```

Install the launch agent that checks daily:

```/Applications/check_macos_sequoia15_security_release.zsh --install```

To allow it to display a notification when a new macOS Sequoia version is detected, open Script Editor (/Applications/Utilities/Script Editor), copy-paste and run ```display notification "test" with title "test"``` and allow Script Editor to display notifications.

Display the help information:

```/Applications/check_macos_sequoia15_security_release.zsh --help```

Print the current Sequoia entries identified and saved into ~/Library/Application Support/macos-sequoia15-watch/seen_entries.txt

```/Applications/check_macos_sequoia15_security_release.zsh --print-current```

Uninstall the launch agent:

```/Applications/check_macos_sequoia15_security_release.zsh --uninstall```

The uninstall command does not delete the logs, last_success_date & seen_entries.txt

~/Library/Application Support/macos-sequoia15-watch/last_success_date

~/Library/Application Support/macos-sequoia15-watch/seen_entries.txt

~/Library/logs/macos-sequoia15-watch.log

~/Library/logs/com.local.macos-sequoia15-watch.err.log

~/Library/logs/com.local.macos-sequoia15-watch.out.log
