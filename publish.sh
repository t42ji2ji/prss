#!/bin/zsh
# 上線一個新版本：改版號、commit、tag、push，從 tag 的乾淨副本做公證過的 PRSS.dmg，發 GitHub Release，部署官網。
#   ./publish.sh 1.0.0 release-notes/1.0.0.md
#   ./publish.sh --dry-run 1.0.0     只在 HEAD 的暫存副本建置、簽名、公證，產出 build/PRSS.dmg；不改版號、不 commit、不 tag、不 push、不發版、不部署
# 只發已經 commit 的東西：工作目錄裡沒 commit 的改動不會進 DMG。
#
# 建置要點：
# - xcodebuild 產出 NetNewsWire.app（執行檔名不能改，資料夾 Application Support/NetNewsWire 跟著它），DMG 裡改名為 PRSS.app。
# - Release 最佳化，但用不開沙盒的 NetNewsWire-dev.entitlements：AI 側欄要啟動使用者自己裝的 claude／codex、讀登入 shell 的 PATH，
#   沙盒會擋。拿掉 application-groups（只給已刪除的 Safari 擴充用，Developer ID 沒有描述檔撐不起）和開發用的 get-task-allow。
# - Hardened runtime（公證要求）不擋 Process 啟動子程式，所以不加任何 runtime 例外。
# - 版號在 xcconfig：MARKETING_VERSION（NetNewsWire_mac_target_common）、CURRENT_PROJECT_VERSION（NetNewsWire_version，每版 +1）。
# 公證用鑰匙圈裡的 notarytool 設定 away-blur（Team S59943574Z，整個開發者帳號共用）。
set -e
cd "${0:A:h}"
REPO=${0:A:h}
DRY=0
[ "$1" = --dry-run ] && { DRY=1; shift }
VERSION=$1
NOTES=${2:+${2:A}}
SIGN=40EE56946432E9A272F0B129ED83D5E843B5EAE8   # Developer ID Application (S59943574Z)
MARKETING=xcconfig/common/NetNewsWire_mac_target_common.xcconfig
BUILDNUM=xcconfig/common/NetNewsWire_version.xcconfig
BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [ $DRY = 1 ]; then
	[ -n "$VERSION" ] || { echo "usage: ./publish.sh --dry-run <version>"; exit 1 }
else
	[ -n "$VERSION" ] && [ -f "$NOTES" ] || { echo "usage: ./publish.sh <version> <notes.md>"; exit 1 }
	[ -z "$(git status --porcelain)" ] || { echo "工作目錄有沒 commit 的改動"; exit 1 }
	git fetch -q && [ "$(git rev-parse HEAD)" = "$(git rev-parse @{u})" ] || { echo "$BRANCH 跟 origin 不同步，先 pull／push"; exit 1 }
fi

# 改版號：寫在 $1 這個 checkout 裡
bump() {
	local build=$(( $(sed -nE 's/^CURRENT_PROJECT_VERSION = ([0-9]+)/\1/p' $1/$BUILDNUM) + 1 ))
	sed -i '' -E "s/^MARKETING_VERSION = .*/MARKETING_VERSION = $VERSION/" $1/$MARKETING
	sed -i '' -E "s/^CURRENT_PROJECT_VERSION = .*/CURRENT_PROJECT_VERSION = $build/" $1/$BUILDNUM
	[ -f $1/site/index.html ] && sed -i '' -E "s|<span class=\"ver\">v[^<]*<|<span class=\"ver\">v$VERSION<|g" $1/site/index.html
	return 0
}

if [ $DRY = 0 ]; then
	bump .
	git add $MARKETING $BUILDNUM
	[ -f site/index.html ] && git add site/index.html
	git commit -q -m "PRSS $VERSION

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
	git tag v$VERSION
	git push -q origin $BRANCH v$VERSION
fi

# 乾淨副本：xcconfig 用 #include? ../../SharedXcodeSettings（缺了不報錯，會默默變成 com.ranchero、開沙盒），所以在旁邊放一個連結
T=$(mktemp -d)
W=$T/prss
ln -s $REPO/../SharedXcodeSettings $T/SharedXcodeSettings
if [ $DRY = 1 ]; then git worktree add -q --detach $W HEAD; bump $W; else git worktree add -q --detach $W v$VERSION; fi
trap "git -C $REPO worktree remove --force $W; rm -rf $T" EXIT
# git 忽略的產生檔，scheme 的 pre-action 會重產；先從主 checkout 拷一份
cp Modules/Secrets/Sources/Secrets/SecretKey.swift $W/Modules/Secrets/Sources/Secrets/

B=$W/build
xcodebuild -project $W/NetNewsWire.xcodeproj -scheme NetNewsWire -configuration Release \
	-destination generic/platform=macOS -derivedDataPath $B/dd \
	DEVELOPER_ENTITLEMENTS=-dev CODE_SIGNING_ALLOWED=NO -quiet build
APP=$B/PRSS.app
ditto $B/dd/Build/Products/Release/NetNewsWire.app $APP
rm -f $APP/Contents/embedded.provisionprofile

ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" $APP/Contents/Info.plist)
V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $APP/Contents/Info.plist)
[ "$ID" = app.dorara.PRSS ] && [ "$V" = $VERSION ] || { echo "建出來的是 $ID $V，不是 app.dorara.PRSS $VERSION（SharedXcodeSettings 沒讀到？）"; exit 1 }

# 簽名：由內往外，先 Frameworks 裡每個 Mach-O，再整個 app；不用 --deep
ENT=$B/PRSS.entitlements
cp Mac/Resources/NetNewsWire-dev.entitlements $ENT
/usr/libexec/PlistBuddy -c "Delete :com.apple.security.application-groups" $ENT
find $APP/Contents/Frameworks -depth \( -name '*.framework' -o -name '*.dylib' \) | while read f; do
	codesign --force --timestamp --options runtime --sign $SIGN "$f"
done
find $APP/Contents/MacOS $APP/Contents/Resources -type f -perm +111 | while read f; do
	file -b "$f" | grep -q Mach-O && [ "$f" != $APP/Contents/MacOS/NetNewsWire ] && codesign --force --timestamp --options runtime --sign $SIGN "$f" || true
done
codesign --force --timestamp --options runtime --entitlements $ENT --sign $SIGN $APP
codesign --verify --deep --strict $APP
SIG=$(codesign -dvv --entitlements - $APP 2>&1)
print -r -- $SIG | grep -q "Authority=Developer ID Application" && print -r -- $SIG | grep -q "flags=0x10000(runtime)" \
	&& ! print -r -- $SIG | grep -q get-task-allow && ! print -r -- $SIG | grep -A2 app-sandbox | grep -q true \
	|| { echo "簽名不對：\n$SIG"; exit 1 }

# 先公證 app 本身並 staple：使用者拖進「應用程式」後第一次打開不用連網也能過 Gatekeeper
ditto -c -k --keepParent $APP $B/PRSS.zip
xcrun notarytool submit $B/PRSS.zip --keychain-profile away-blur --wait --timeout 30m
xcrun stapler staple $APP
STAGE=$B/dmg && mkdir -p $STAGE
ditto $APP $STAGE/PRSS.app && ln -s /Applications $STAGE/Applications
# DMG 檔名固定，下載連結指向 releases/latest/download/PRSS.dmg
DMG=$B/PRSS.dmg
hdiutil create -volname "PRSS $VERSION" -srcfolder $STAGE -format UDZO -quiet $DMG
codesign --force --timestamp --sign $SIGN $DMG
xcrun notarytool submit $DMG --keychain-profile away-blur --wait --timeout 30m
xcrun stapler staple $DMG
spctl --assess --type open --context context:primary-signature -v $DMG

if [ $DRY = 1 ]; then
	mkdir -p build && rm -rf build/PRSS.app build/PRSS.dmg && ditto $APP build/PRSS.app && cp $DMG build/PRSS.dmg
	echo "dry run done: $REPO/build/PRSS.dmg"
	exit 0
fi

gh release create v$VERSION $DMG --repo t42ji2ji/prss --title "PRSS $VERSION" --notes-file $NOTES
# 官網（prss.dorara.app）：下載鈕連 latest，所以 release 建好之後才部署
[ -d $W/site ] && CLOUDFLARE_ACCOUNT_ID=$CLOUDFLARE_AC_ID npx wrangler pages deploy $W/site --project-name prss --branch main --commit-dirty=true
echo "done: PRSS $VERSION"
