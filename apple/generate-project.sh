#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate --spec project.yml
# XcodeGen writes StoreKit references under LaunchAction only. Use the same
# local catalog when Xcode runs the UI tests from TestAction.
python3 - <<'PY'
from pathlib import Path
scheme = Path('YuBing.xcodeproj/xcshareddata/xcschemes/YuBing.xcscheme')
xml = scheme.read_text()
start = xml.index('      <StoreKitConfigurationFileReference')
end = xml.index('\n', xml.index('</StoreKitConfigurationFileReference>', start))
reference = xml[start:end]
xml = xml[:start] + xml[end+1:]
scheme.write_text(xml.replace('   </TestAction>', reference + '\n   </TestAction>'))
PY
