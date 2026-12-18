#!/bin/zsh

set -euo pipefail
trap 'print -u2 -r -- "[ERROR] $0:$LINENO: command failed (exit code: $?)"' ZERR

# 主机名：HostName 是系统主机名，ComputerName 是显示名称，LocalHostName 是 Bonjour 本地主机名。
# 列出当前值，确认后才替换成下面写死的值；默认不替换。
typeset -A host_names=(
  HostName "macbook-pro"
  ComputerName "Jack-Macbook-Pro"
  LocalHostName "Jack-Macbook-Pro"
)
host_keys=(HostName ComputerName LocalHostName)
host_names_differ=false
for key in $host_keys; do
  # 未设置时 scutil --get 会失败，例如新机器上的 HostName。
  current="$(scutil --get "$key" 2>/dev/null || print -r -- '(未设置)')"
  print -r -- "$key: $current -> ${host_names[$key]}"
  [[ "$current" == "${host_names[$key]}" ]] || host_names_differ=true
done
if [[ "$host_names_differ" == false ]]; then
  print -r -- '主机名已是目标值，跳过。'
elif read -r 'answer?是否替换为以上目标值? [y/N] ' && [[ "$answer" == [yY] ]]; then
  for key in $host_keys; do
    sudo scutil --set "$key" "${host_names[$key]}"
  done
else
  print -r -- '保留当前主机名。'
fi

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

# 关闭网页文本输入控件的自动拼写纠正。
defaults write NSGlobalDomain WebAutomaticSpellingCorrectionEnabled -bool false

# 关闭简体拼音输入法的自动纠正。
defaults write com.apple.inputmethod.CoreChineseEngineFramework autocorrectionEnabled -bool false

# 关闭简体拼音输入法的联想词。
defaults write com.apple.inputmethod.CoreChineseEngineFramework showAssociatedWords -bool false

# 关闭键盘中的 Mixmoji 表情建议。
defaults write com.apple.keyboard.preferences IsMixmojiSuggestionsEnabled -bool false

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
defaults write com.apple.finder SidebarTagsSctionDisclosedState -bool true

# ── Finder 视图布局 ──

# 将 Finder 默认视图设为列表（Nlsv）。
defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"

# 将 Finder 的分组排列字段设为名称。
defaults write com.apple.finder FXArrangeGroupViewBy -string Name

# 默认不对 Finder 项目分组。
defaults write com.apple.finder FXPreferredGroupBy -string None


# ── 窗口、桌面与台前调度 ──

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

# 关闭按最近使用情况自动重新排列桌面空间。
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

# ── Spotlight ──

# 启用 Spotlight 剪贴板历史。
defaults write com.apple.Spotlight PasteboardHistoryEnabled -bool true

# 将剪贴板历史保留时长设为 7 天（604800 秒）。
defaults write com.apple.Spotlight PasteboardHistoryTimeout -int 604800

# ── 截图与录屏 ──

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

# 退出登录时不保存下次登录要恢复的窗口。
defaults write com.apple.loginwindow TALLogoutSavesState -bool false


# 通知系统重新加载当前用户的设置。
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u ||
  print -u2 -r -- "[WARNING] 未能重新加载系统设置，部分设置可能需要注销后才会生效。"

# 重启 Finder、菜单栏服务和窗口管理器，使相关设置生效。
for app in Finder SystemUIServer WindowManager; do
    killall "$app" || print -u2 -r -- "[WARNING] 未能重启 $app，进程可能未运行；请注销或重启后确认设置。"
done

# 重启 Dock，使应用列表和外观设置生效。
killall Dock || print -u2 -r -- "[WARNING] 未能重启 Dock，进程可能未运行；请注销或重启后确认设置。"
