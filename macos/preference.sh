#!/bin/zsh

set -euo pipefail
trap 'print -u2 -r -- "[ERROR] $0:$LINENO: command failed (exit code: $?)"' ZERR

# ── 00. 电脑名称 ──

# 将系统主机名设为 Jack。
sudo scutil --set HostName "Jack"

# 将电脑的显示名称设为 Jack Sparrow。
sudo scutil --set ComputerName "Jack Sparrow"

# 将 Bonjour 本地主机名设为 Jack。
sudo scutil --set LocalHostName "Jack Sparrow"

# ── 01. 外观 ──

# 使用深色外观。
defaults write NSGlobalDomain AppleInterfaceStyle -string Dark

# 允许桌面壁纸颜色影响窗口背景。
defaults write NSGlobalDomain AppleReduceDesktopTinting -bool false

# 保留系统列表的默认尺寸档位。
defaults write NSGlobalDomain NSTableViewDefaultSizeMode -int 2

# ── 02. 键盘与输入法 ──

# 默认将 F1–F12 用作标准功能键。
defaults write NSGlobalDomain com.apple.keyboard.fnState -bool true

# 关闭长按 Caps Lock 切换关闭状态的行为。
defaults write com.apple.HIToolbox AppleCapsLockPressAndHoldToggleOff -bool false

# 将 Fn／地球键的单独按键操作设为“不执行操作”。
defaults write com.apple.HIToolbox AppleFnUsageType -int 0

# 允许不同文稿分别记住所使用的输入法。
defaults write com.apple.HIToolbox AppleGlobalTextInputProperties '<dict><key>TextInputGlobalPropertyPerContextInput</key><true/></dict>'

# 在菜单栏显示输入法菜单。
defaults write com.apple.TextInputMenu visible -bool true

# ── 03. 文本输入与替换 ──

# 关闭系统文本输入的自动拼写纠正。
defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false

# 关闭输入时的连续拼写检查。
defaults write NSGlobalDomain NSAllowContinuousSpellChecking -bool false

# 关闭拼写检查语言的自动识别。
defaults write NSGlobalDomain KB_SpellingLanguage '<dict><key>KB_SpellingLanguageIsAutomatic</key><false/></dict>'

# 关闭自动将句首字母大写。
defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false

# 关闭输入时的行内预测文字。
defaults write NSGlobalDomain NSAutomaticInlinePredictionEnabled -bool false

# 关闭连按空格自动插入句号。
defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false

# 关闭自动文本补全。
defaults write NSGlobalDomain NSAutomaticTextCompletionEnabled -bool false

# 关闭文稿时始终询问是否保存更改。
defaults write NSGlobalDomain NSCloseAlwaysConfirmsChanges -bool true

# 将双引号和单引号的替换样式设为直引号。
defaults write NSGlobalDomain NSUserQuotesArray -array \
  '<string>"</string>' \
  '<string>"</string>' \
  '<string>'"'"'</string>' \
  '<string>'"'"'</string>'

# 关闭网页文本输入控件的自动拼写纠正。
defaults write NSGlobalDomain WebAutomaticSpellingCorrectionEnabled -bool false

# 关闭简体拼音输入法的自动纠正。
defaults write com.apple.inputmethod.CoreChineseEngineFramework autocorrectionEnabled -bool false

# 关闭简体拼音输入法的联想词。
defaults write com.apple.inputmethod.CoreChineseEngineFramework showAssociatedWords -bool false

# 关闭键盘中的 Mixmoji 表情建议。
defaults write com.apple.keyboard.preferences IsMixmojiSuggestionsEnabled -bool false

# ── 04. 系统快捷键 ──

# 启用调度中心 Option+Tab。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 32 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>48</integer><integer>524288</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用应用程序窗口 Shift+Option+Tab。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 34 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>48</integer><integer>655360</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用选择上一个输入法 Control+Space。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 60 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>262144</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用选择下一个输入法 Control+Option+Space。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>786432</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用显示 Spotlight 搜索  Option+Space。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>524288</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用显示 Finder 搜索  Option+Command+Space。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 65 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>49</integer><integer>1572864</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用向左切换桌面空间  Control+Fn+←。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 79 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>123</integer><integer>8650752</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用向右切换桌面空间 Control+Fn+→。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 81 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>124</integer><integer>8650752</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用应用启动界面快捷键 Command+Space。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 160 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用最小化窗口 Command+M。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 233 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>109</integer><integer>46</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口填充 Control+Fn+F。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 237 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>102</integer><integer>3</integer><integer>8650752</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口居中 Control+Fn+C。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 238 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>99</integer><integer>8</integer><integer>8650752</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口恢复 Control+Fn+R。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 239 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>114</integer><integer>15</integer><integer>8650752</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口左右排列 Shift+Control+Fn+←。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 248 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>123</integer><integer>8781824</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口右左排列 Shift+Control+Fn+→。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 249 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>124</integer><integer>8781824</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口上下排列 Shift+Control+Fn+↑。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 250 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>126</integer><integer>8781824</integer></array><key>type</key><string>standard</string></dict></dict>'

# 启用窗口下上排列 Shift+Control+Fn+↓。
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 251 '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>125</integer><integer>8781824</integer></array><key>type</key><string>standard</string></dict></dict>'


# ── 05. 鼠标与滚动 ──

# 启用拖拽悬停自动打开文件夹。
defaults write NSGlobalDomain com.apple.springing.enabled -bool true

# 关闭自然滚动。
defaults write NSGlobalDomain com.apple.swipescrolldirection -bool false

# ── 12. Finder 窗口与文件操作 ──

# 显示所有文件的扩展名。
defaults write NSGlobalDomain AppleShowAllExtensions -bool true

# 新建 Finder 窗口时打开指定文件夹（PfLo）。
defaults write com.apple.finder NewWindowTarget -string "PfLo"

# 将新建 Finder 窗口的默认文件夹设为用户主目录。
defaults write com.apple.finder NewWindowTargetPath -string "file://$HOME"

# 自动移除废纸篓中超过 30 天的项目。
defaults write com.apple.finder FXRemoveOldTrashItems -bool true

# 在 Finder 搜索时默认搜索当前文件夹。
defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"

# 关闭修改文件扩展名时的警告。
defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false

# 按名称排序时将文件夹放在文件前面。
defaults write com.apple.finder _FXSortFoldersFirst -bool true

# ── 13. Finder 显示与侧栏 ──

# 显示 Finder 底部状态栏。
defaults write com.apple.finder ShowStatusBar -bool true

# 在应用的文件选择窗口中显示侧栏。
defaults write com.apple.finder FK_AppCentricShowSidebar -bool true

# 不在桌面显示外置磁盘图标。
defaults write com.apple.finder ShowExternalHardDrivesOnDesktop -bool false

# 不在桌面显示内置磁盘图标。
defaults write com.apple.finder ShowHardDrivesOnDesktop -bool false

# 显示 Finder 底部路径栏。
defaults write com.apple.finder ShowPathbar -bool true

# 默认隐藏 Finder 预览栏。
defaults write com.apple.finder ShowPreviewPane -bool false

# 隐藏 Finder 侧栏中的最近使用标签。
defaults write com.apple.finder ShowRecentTags -bool false

# 不在桌面显示可移除介质图标。
defaults write com.apple.finder ShowRemovableMediaOnDesktop -bool false

# 显示 Finder 侧栏。
defaults write com.apple.finder ShowSidebar -bool true

# 展开 Finder 侧栏的设备分区。
defaults write com.apple.finder SidebarDevicesSectionDisclosedState -bool true

# 展开 Finder 侧栏的位置分区。
defaults write com.apple.finder SidebarPlacesSectionDisclosedState -bool true

# 折叠 Finder 侧栏的标签分区。
defaults write com.apple.finder SidebarTagsSctionDisclosedState -bool false

# ── 14. Finder 视图布局 ──

# 将 Finder 默认视图设为列表（Nlsv）。
defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"

# 将 Finder 的分组排列字段设为名称。
defaults write com.apple.finder FXArrangeGroupViewBy -string Name

# 默认不对 Finder 项目分组。
defaults write com.apple.finder FXPreferredGroupBy -string None

# ── 16. Dock ──

# 关闭 Dock 中的最近使用应用区域。
defaults write com.apple.dock show-recents -bool false

# 关闭 Dock 自动隐藏，始终显示 Dock。
defaults write com.apple.dock autohide -bool false

# 窗口最小化时使用缩放动画。
defaults write com.apple.dock mineffect -string scale

# 将窗口最小化到对应的应用图标。
defaults write com.apple.dock minimize-to-application -bool true

# 将 Dock 放在屏幕底部。
defaults write com.apple.dock orientation -string bottom

# 清空 Dock 右侧固定的文件夹和文件项目。
defaults write com.apple.dock persistent-others -array

# ── 17. 窗口、桌面与台前调度 ──

# 在普通桌面模式隐藏小组件。
defaults write com.apple.WindowManager StandardHideWidgets -bool true

# 在台前调度模式隐藏小组件。
defaults write com.apple.WindowManager StageManagerHideWidgets -bool true

# 双击窗口标题栏时执行“最大化”。
defaults write NSGlobalDomain AppleActionOnDoubleClick -string Maximize

# 关闭双击标题栏最小化窗口。
defaults write NSGlobalDomain AppleMiniaturizeOnDoubleClick -bool false

# 切换应用时，跳转到该应用已有窗口所在的空间。
defaults write NSGlobalDomain AppleSpacesSwitchOnActivate -bool true

# 关闭拖动窗口到屏幕顶部进入调度中心。
defaults write com.apple.dock enterMissionControlByTopWindowDrag -bool false

# 按最近使用情况自动重新排列桌面空间。
defaults write com.apple.dock mru-spaces -bool false

# 保留台前调度的应用窗口分组方式（1）。
defaults write com.apple.WindowManager AppWindowGroupingBehavior -int 1

# 启用台前调度最近应用区域的自动隐藏。
defaults write com.apple.WindowManager AutoHide -bool true

# 关闭点击桌面壁纸显示桌面的行为。
defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false

# 关闭平铺窗口之间的留白。
defaults write com.apple.WindowManager EnableTiledWindowMargins -bool false

# 启用 WindowManager 的隐藏桌面偏好。
defaults write com.apple.WindowManager HideDesktop -bool true

# 在普通桌面模式隐藏桌面项目。
defaults write com.apple.WindowManager StandardHideDesktopIcons -bool true

# 让不同显示器使用独立的桌面空间。
defaults write com.apple.spaces spans-displays -bool false

# ── 18. 菜单栏与控制中心 ──

# 在菜单栏时钟中显示上午／下午标记。
defaults write com.apple.menuextra.clock ShowAMPM -bool true

# 保留菜单栏时钟的日期显示模式（0）。
defaults write com.apple.menuextra.clock ShowDate -int 0

# 在菜单栏时钟中显示星期。
defaults write com.apple.menuextra.clock ShowDayOfWeek -bool true

# 禁止显示来自其他设备的实时活动。
defaults write com.apple.controlcenter RemoteLiveActivitiesEnabled -bool false

# 保留隔空投送菜单栏项目的显示档位。
defaults -currentHost write com.apple.controlcenter AirDrop -int 8

# 关闭隔空播放接收器。
defaults -currentHost write com.apple.controlcenter AirplayReceiverEnabled -bool false

# 保留专注模式菜单栏项目的显示档位。
defaults -currentHost write com.apple.controlcenter FocusModes -int 2

# 关闭控制中心建议。
defaults -currentHost write com.apple.controlcenter ShowSuggestions -bool false

# 保留 Spotlight 菜单栏项目的显示档位。
defaults -currentHost write com.apple.controlcenter Spotlight -int 8

# ── 19. Spotlight ──

# 启用 Spotlight 剪贴板历史。
defaults write com.apple.Spotlight PasteboardHistoryEnabled -bool true

# 将剪贴板历史保留时长设为 7 天（604800 秒）。
defaults write com.apple.Spotlight PasteboardHistoryTimeout -int 604800

# ── 20. 截图与录屏 ──

# 截图和录屏目录不存在时先创建，已有目录保持不变。
mkdir -p -- "$HOME/Pictures/Screenshots"

# 将通用截图保存目录设为 ~/Pictures/Screenshots。
defaults write com.apple.screencapture location -string "$HOME/Pictures/Screenshots"

# 将截图文件保存目录设为 ~/Pictures/Screenshots。
defaults write com.apple.screencapture location-screenshot -string "$HOME/Pictures/Screenshots"

# 将录屏文件保存目录设为 ~/Pictures/Screenshots。
defaults write com.apple.screencapture location-screenrecording -string "$HOME/Pictures/Screenshots"

# 将通用截图输出目标设为剪贴板。
defaults write com.apple.screencapture target -string clipboard

# 将录屏输出为文件。
defaults write com.apple.screencapture target-screenrecording -string file

# 将截图输出到剪贴板。
defaults write com.apple.screencapture target-screenshot -string clipboard

# ── 22. 屏幕保护与登录 ──

# 本机空闲 120 秒后启动屏幕保护程序。
defaults -currentHost write com.apple.screensaver idleTime -int 120

# 退出登录时不保存下次登录要恢复的窗口。
defaults write com.apple.loginwindow TALLogoutSavesState -bool false

# 启用减少动态效果。
defaults write com.apple.universalaccess reduceMotion -bool true

# ── 27. TextEdit ──

# 让 TextEdit 默认新建纯文本文件。
defaults write com.apple.TextEdit RichText -bool false || {
    exit_code=$?
    print -u2 -r -- "[ERROR] 无法写入 TextEdit 偏好（退出码 $exit_code），请检查终端的完全磁盘访问权限。"
    exit "$exit_code"
}

# ── 28. Safari ──

# 常规与标签页

# 将 Safari 主页设为 https://www.google.com/ncr。
if defaults write com.apple.Safari HomePage -string https://www.google.com/ncr; then
    # 将 Safari 保存的搜索引擎偏好设为 Google。
    defaults write com.apple.Safari SearchProviderShortName -string Google

    # 关闭 Safari 的通用搜索建议偏好。
    defaults write com.apple.Safari UniversalSearchEnabled -bool false

    # 关闭快速网站搜索。
    defaults write com.apple.Safari WebsiteSpecificSearchEnabled -bool false

    # 关闭预先载入最点选搜索结果。
    defaults write com.apple.Safari PreloadTopHit -bool false

    # 界面与起始页

    # 显示个人收藏栏。
    defaults write com.apple.Safari ShowFavoritesBar-v2 -bool true

    # 新窗口默认隐藏侧栏。
    defaults write com.apple.Safari ShowSidebarInNewWindows -bool false

    # 起始页默认隐藏侧栏。
    defaults write com.apple.Safari ShowSidebarInTopSites -bool false
else
    exit_code=$?
    print -u2 -r -- "[ERROR] 无法写入 Safari 偏好（退出码 $exit_code），请在系统设置中为执行脚本的终端启用完全磁盘访问权限。"
    exit "$exit_code"
fi

# ── 应用设置 ──

# 通知系统重新加载当前用户的设置。
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u

# 重启 Finder、菜单栏服务和窗口管理器，使相关设置生效。
for app in Finder SystemUIServer WindowManager; do
    killall "$app" || print -u2 -r -- "[WARNING] 未能重启 $app，进程可能未运行；请注销或重启后确认设置。"
done

# 重启 Dock，使应用列表和外观设置生效。
killall Dock || print -u2 -r -- "[WARNING] 未能重启 Dock，进程可能未运行；请注销或重启后确认设置。"
