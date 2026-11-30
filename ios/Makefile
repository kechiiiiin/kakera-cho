# かけら帳（kakera-cho）iOS — よく使う手順（便り tayori/ios と同じ組み立て）
#
# ---- 小さな直しを数分で確かめる（ふだんはこれだけ） ----
#   make fixture    置いておく検証用の環境を作る（作り直しも同じ・冪等）。ios/build/fixture/ に検証用のかけら帳と港の D1・擬似写真、
#                   専用のシミュレータ Kakera-Fixture（写真・予定・軌跡入り）。啓輔さんの .wrangler/state には触らない
#   make dev-up     検証用のかけら帳（:4321）と港（:8793）を裏で立てる（二重には立てない）。make dev-down で止める・make dev-status
#   make snap SCENE=editor.pasted-photo [AT=0,100,300,1000]
#                   サーバー不要。差分ビルド → 入れ直し → 録った応答（Fixtures/api）で場面（App/Debug/Scenes.swift）を開き、
#                   読み込みが済んだ合図でアプリが build/snap/SCENE.png と .json（部品の位置）を書く。AT は操作の後の時間差の連写
#   make fixtures-record  検証用サーバーを立てて全場面を1回流し、アプリが受けた応答を Fixtures/api に録り直す（擬似データだけ）
#   make shot DATE=2026-11-27 [NAME=名前] [ARGS="-kakeraScrollTo map"] [WAIT=秒]
#                   本物の検証用サーバー（make dev-up）で1枚。差分ビルド → 入れ直し → 「今日」を DATE にして開き → build/shot-NAME.png
#   make unit       単体テスト。App/Core（画面に依らない決まり）を Mac で直接 swift test（シミュレータを起こさない・十数秒）。make test も同じ
#   make down       作業の終わりに必ず。検証用のサーバーとシミュレータを止める（起動したままだとメモリを持ち続ける）
#   make doctor     Mac の混み具合。ビルドの前にも自動で出る。⚠️ が出たら10分待たずに報告して止まる
#   make unit-sim   今までの単体テスト（Tests/ の XCTest 全部をシミュレータで。UIKit・画面に触る分も入る）。配布前や画面の決まりを直したとき
#
# ---- そのほか ----
#   make generate   xcodegen で .xcodeproj を作る（生成物はコミットしない）。全画面 SwiftUI（WebView は使わない・かけら帳ネイティブ化設計）
#   make fixtures   Swift に移した決まりの期待値を Web の関数（src/lib）から書き出す（Tests/Fixtures/rules.json・コミットする）
#   make roundtrip  本番の全かけらの本文を読み取りだけで取り出し（wrangler d1 execute --remote の SELECT・build/ に置く・gitignore）、
#                   書く欄に入れて触らずに出すと1文字も変わらないことを XCTest で確かめる（Mac の swift test で EditorDocument の往復も）
#   make sim        シミュレータ向けにビルドだけ通す（Team ID 不要・アドホック署名・arm64 だけ）
#   make run-local  シミュレータ Kakera-iPhone で起動し、ローカルの Worker（かけら帳 :4321・港 :8793）に向ける
#   make run-local-minato-prod  かけら帳はローカル・港は本番（読むだけ。トークンはアプリのキーチェーンに入っていること）
#   make archive    TestFlight 向けアーカイブ（既定は Beta＝最適化なし・自動署名）。サービストークンをこの Mac のキーチェーンから埋め込む
#   make archive-optimized / release-optimized  最適化つき（Release）の archive／配布
#   build/timing.jsonl に各段（app・shot・unit・unit-sim・archive・export/upload・Apple の処理完了 asc-valid）の秒を残す。
#                   表は scripts/timing-report.sh。iOS のビルドは build/ios-build.lock で同時に1本（待った秒数を表示）
#   make export-testflight  .ipa を build/export/ に書き出す（送らない）
#   make upload     API キーで App Store Connect へ上げる（Release.local.env と .p8 が要る）
#   make release    archive（Beta）→ upload（ビルド番号は日時で自動）。上げた後、Apple 側の処理完了を裏で見張って timing.jsonl に残す
#   make icon       アプリアイコンを描き直す
#
# Team ID は ~/.config/kazoku-keijiban/team-id（1行・家族掲示板・便りと同じチーム）か `make ... TEAM=XXXXXXXXXX`。

PROJECT = kakera.xcodeproj
SCHEME  = Kakera
BUNDLE  = jp.kechiiiiin.kakera
CONF    = $(HOME)/.config/kazoku-keijiban
TEAM   ?= $(shell cat $(CONF)/team-id 2>/dev/null)
export KAKERA_TEAM_ID = $(TEAM)
PHONE_SIM  = Kakera-iPhone
PHONE_TYPE = iPhone 17
# 検証用のシミュレータ（make fixture が作る・予定と軌跡入り）。shot・unit-sim はこれを使う
SIM       ?= Kakera-Fixture
LOCAL_KAKERA = http://127.0.0.1:4321
LOCAL_MINATO = http://127.0.0.1:8793
APP     = build-sim/Build/Products/Debug-iphonesimulator/Kakera.app

ARCHIVE = build/Kakera.xcarchive
# サービストークンの出どころ（ビルドする Mac のキーチェーン。読むだけで書き込まない）
KC_SERVICE ?= kakera-token
SECRETS = Secrets.xcconfig

.PHONY: snap fixtures-record archive-optimized release-optimized fixture dev-up dev-down dev-status down doctor sim-reaper-plist install-sim-reaper uninstall-sim-reaper shot unit unit-sim app \
	 generate test fixtures roundtrip sim run-local run-local-minato-prod icon clean archive upload \
	export-testflight release require-team require-asc-key require-sim FORCE

# ---------------- 生成とビルド（変わったときだけ） ----------------
# .xcodeproj は project.yml かファイルの並び（足した・消した）が変わったときだけ作り直す（中身の変更では作り直さない）
build/.srclist: FORCE
	@mkdir -p build
	@find App Tests -type f | sort > $@.tmp; if cmp -s $@.tmp $@; then rm $@.tmp; else mv $@.tmp $@; fi
$(PROJECT)/project.pbxproj: project.yml build/.srclist
	xcodegen generate --quiet
generate:
	xcodegen generate

require-sim:
	@xcrun simctl list devices | grep -q "$(SIM) (" || { echo "❌ シミュレータ $(SIM) がありません。先に make fixture"; exit 1; }

DEST = -destination 'platform=iOS Simulator,name=$(SIM)'
XCB  = xcodebuild -project $(PROJECT) -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=- $(DEST)
APP_SRC := $(shell find App -type f 2>/dev/null) project.yml

# アプリだけ（App/ が変わったときだけ xcodebuild を呼ぶ）
build/.app-built: $(PROJECT)/project.pbxproj $(APP_SRC) | require-sim
	@scripts/doctor.sh
	@CONF_NAME=Debug scripts/step.sh app -- bash -c "$(XCB) -scheme $(SCHEME) build > build/app-build.log 2>&1" || true
	@grep -E '(error|warning):|BUILD (SUCCEEDED|FAILED)' build/app-build.log | grep -v 'BUILD SUCCEEDED' || true
	@grep -q 'BUILD SUCCEEDED' build/app-build.log || { echo "❌ ビルドに失敗（build/app-build.log）"; exit 1; }
	@touch $@
app: build/.app-built

# ---------------- 小さな直しを数分で確かめる ----------------
fixture: $(PROJECT)/project.pbxproj
	SIM=$(SIM) scripts/fixture.sh

dev-up:
	@scripts/dev.sh up
dev-down:
	@scripts/dev.sh down
dev-status:
	@scripts/dev.sh status
# 作業の終わりに必ず: 検証用のサーバーを止め、シミュレータも止める（起動したままだと 1台で数GB を持ち続け、次のビルドが詰まる）
down:
	@scripts/dev.sh down
	-@xcrun simctl shutdown "$(SIM)" 2>/dev/null; echo "シミュレータ $(SIM) を止めました"
# Mac の混み具合（メモリの出し入れ・多く持っているもの・同時に動く重い処理）。app / shot / sim / unit-sim / archive の前にも自動で出る
doctor:
	@scripts/doctor.sh
# 放置されたシミュレータを止める見張りを launchd に入れる（Mac 全体・5分ごと・一度入れれば以後ずっと）。ログは ~/Library/Logs/sim-reaper.log
# 自動モードでは常駐の登録が止まるので、入れるのは啓輔さんの手で1回: make -C ~/work/kakera-cho/ios install-sim-reaper
REAPER_PLIST ?= $(HOME)/Library/LaunchAgents/jp.kechiiiiin.sim-reaper.plist
sim-reaper-plist:
	@printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
	  '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
	  '<plist version="1.0"><dict>' \
	  '<key>Label</key><string>jp.kechiiiiin.sim-reaper</string>' \
	  '<key>ProgramArguments</key><array><string>/bin/bash</string><string>$(CURDIR)/scripts/sim-reaper.sh</string></array>' \
	  '<key>StartInterval</key><integer>300</integer>' \
	  '<key>RunAtLoad</key><true/>' \
	  '<key>ProcessType</key><string>Background</string>' \
	  '<key>StandardOutPath</key><string>$(HOME)/Library/Logs/sim-reaper.log</string>' \
	  '<key>StandardErrorPath</key><string>$(HOME)/Library/Logs/sim-reaper.log</string>' \
	  '</dict></plist>' > $(REAPER_PLIST)
	@plutil -lint $(REAPER_PLIST) > /dev/null
install-sim-reaper: sim-reaper-plist
	@mkdir -p $(HOME)/Library/Logs
	-@launchctl bootout gui/$$(id -u)/jp.kechiiiiin.sim-reaper 2>/dev/null
	@launchctl bootstrap gui/$$(id -u) $(REAPER_PLIST)
	@sleep 2; launchctl print gui/$$(id -u)/jp.kechiiiiin.sim-reaper > /dev/null && echo "✅ 見張りを入れました（5分ごと・ログ ~/Library/Logs/sim-reaper.log）" || echo "❌ 入っていません"
uninstall-sim-reaper:
	-@launchctl bootout gui/$$(id -u)/jp.kechiiiiin.sim-reaper 2>/dev/null
	@rm -f $(REAPER_PLIST) && echo "見張りを外しました"

shot: build/.app-built
	@SIM=$(SIM) DATE="$(DATE)" NAME="$(NAME)" ARGS="$(ARGS)" WAIT="$(WAIT)" scripts/step.sh shot -- scripts/shot.sh

# サーバー無しで場面を撮る（App/Debug/Scenes.swift の台帳・Fixtures/api の録った応答）
SCENE ?= day
snap: build/.app-built
	@SIM=$(SIM) SCENE="$(SCENE)" AT="$(AT)" ARGS="$(ARGS)" scripts/step.sh snap -- scripts/snap.sh

# 録り直し: 検証用サーバー（make fixture の擬似データ）を立てて、全場面をアプリに流し、受けた応答を Fixtures/api に上書きする。
# 書き込み（かけら・写真の upload・軌跡）は録るときも本物へ流さない。使わなくなった録りは手で消す。終わったら make down
SCENES = day day.map editor.empty editor.pasted-photo editor.pasted-photo-portrait editor.pasted-photo-wide editor.photos-in-text editor.pasted-photo-kb-hide katachi.read convert
fixtures-record: build/.app-built
	@scripts/dev.sh up
	@for s in $(SCENES); do SIM=$(SIM) SCENE=$$s RECORD=1 scripts/step.sh snap -- scripts/snap.sh || exit 1; done
	@echo "録りました: $$(find Fixtures/api -type f | wc -l | tr -d ' ') ファイル（Fixtures/api）。実名が無いことを確かめてからコミット"

# 単体テスト（Mac で直接）。ios/Package.swift が App/Core をモジュール Kakera としてビルドし、Tests/ の XCTest を回す
# （書く欄の往復・モザイクの JPEG・地図のカメラのように UIKit や画面の型に触るものは #if os(iOS) で unit-sim だけ）。
# --build-system native: 既定の swiftbuild より no-op 11秒→6秒・1行変更 18秒→11秒（2026-11-29 計測）。native が無くなったら外す
unit:
	@mkdir -p build
	@scripts/check-map.sh
	@scripts/check-scenes.sh
	@scripts/step.sh unit --nolock -- bash -c 'swift test --build-system native --scratch-path .build > build/unit.log 2>&1'; rc=$$?; \
	  grep -E "error:|Executed [0-9]+ tests|with [1-9][0-9]* failures" build/unit.log; exit $$rc
test: unit

# 今までの単体テスト（シミュレータ・スキーム Kakera のテストは KakeraTests だけ。UI テストは 2026-11-30 にやめた）
UNIT_SIM = $(SIM)
unit-sim: $(PROJECT)/project.pbxproj
	@mkdir -p build
	@scripts/doctor.sh
	@xcrun simctl list devices | grep -q "$(UNIT_SIM) (" || xcrun simctl create "$(UNIT_SIM)" "$(PHONE_TYPE)" > /dev/null
	@scripts/step.sh unit-sim -- bash -c "xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=iOS Simulator,name=$(UNIT_SIM)' \
	  -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=- -only-testing:KakeraTests test > build/test.log 2>&1"; rc=$$?; \
	  grep -E "(error|warning):|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)" build/test.log; exit $$rc

fixtures:
	@mkdir -p build
	../node_modules/.bin/esbuild scripts/rule-fixtures.ts --bundle --platform=node --format=esm --target=node20 \
	  --outfile=build/rule-fixtures.mjs --log-level=warning
	node build/rule-fixtures.mjs > Tests/Fixtures/rules.json

# 本番の本文（読み取りだけ）。⚠️ 実名を含むので build/（gitignore）に置き、リポジトリに入れない
BODIES = build/roundtrip/bodies.json
roundtrip: $(PROJECT)/project.pbxproj
	@mkdir -p build/roundtrip
	cd .. && npx wrangler d1 execute kakera --remote --json --command "SELECT id, body FROM kakera ORDER BY id" > ios/$(BODIES)
	@# Mac: 本文を文字と塊に分けてつなぎ直すと1バイトも変わらない（App/Core/EditorDocument.swift）
	@set -o pipefail; KAKERA_BODIES="$(CURDIR)/$(BODIES)" swift test --build-system native --scratch-path .build \
	  --filter EditorDocumentTests/testProductionBodiesRoundTrip 2>&1 | tee build/roundtrip-mac.log | grep -E "error:|roundtrip-mac|Executed [0-9]+ tests"
	@# シミュレータ: 書く欄に入れて触らずに取り出すと1文字も変わらない（塊は添付の1文字になる）
	@set -o pipefail; TEST_RUNNER_KAKERA_BODIES="$(CURDIR)/$(BODIES)" xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
	  -destination 'platform=iOS Simulator,name=$(SIM)' -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=- \
	  -only-testing:KakeraTests/EditorRoundTripTests test 2>&1 | tee build/roundtrip.log | \
	  grep -E "(error):|roundtrip|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)"

# generic 宛ては既定で x86_64 も作る（1回 150秒・特定端末の build と交互に呼ぶたび作り直し）。ARCHS=arm64 にすると
# 特定端末（make app・shot・unit-sim）と同じ arm64 の成果物をそのまま使い、作り直さない（2026-11-29 計測: 152秒 → 16秒）
sim: $(PROJECT)/project.pbxproj
	@scripts/doctor.sh
	@set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
	  -destination 'generic/platform=iOS Simulator' -configuration Debug ARCHS=arm64 \
	  -derivedDataPath build-sim CODE_SIGN_IDENTITY=- build 2>&1 | tee build-sim.log | grep -E '(error|warning):|BUILD (SUCCEEDED|FAILED)'
	@echo "✅ シミュレータ向けのビルドは通る"

# DEBUG ビルドだけ: 起動引数でつなぎ先をローカルに上書きする（App/Config.swift）。ローカルの Worker は認証を迂回する（DEV_BYPASS_AUTH）
run-local: sim
	@xcrun simctl list devices | grep -q "$(PHONE_SIM) (" || xcrun simctl create "$(PHONE_SIM)" "$(PHONE_TYPE)" > /dev/null
	@xcrun simctl boot "$(PHONE_SIM)" 2>/dev/null || true
	xcrun simctl install "$(PHONE_SIM)" $(APP)
	xcrun simctl launch --terminate-running-process "$(PHONE_SIM)" $(BUNDLE) -kakeraBaseURL $(LOCAL_KAKERA) -minatoBaseURL $(LOCAL_MINATO)

# 港は本番（minato.kechiiiiin.com・トークン付き）を読む。かけらの書き込みはローカルのかけら帳へ
run-local-minato-prod: sim
	@xcrun simctl list devices | grep -q "$(PHONE_SIM) (" || xcrun simctl create "$(PHONE_SIM)" "$(PHONE_TYPE)" > /dev/null
	@xcrun simctl boot "$(PHONE_SIM)" 2>/dev/null || true
	xcrun simctl install "$(PHONE_SIM)" $(APP)
	xcrun simctl launch --terminate-running-process "$(PHONE_SIM)" $(BUNDLE) -kakeraBaseURL $(LOCAL_KAKERA) -minatoBaseURL reset

# ---------------- TestFlight ----------------
# 署名は API キー＋ -allowProvisioningUpdates の自動署名（便り・縁側・家族掲示板と同形）。
# xcodebuild の全文ログ（build/archive.log・build/export.log）には API キーのパスと Key ID が出る。build/ は gitignore 済み
RELEASE_ENV   = Release.local.env
EXPORT_DIR    = build/export
EXPORT_PLIST  = build/ExportOptions.generated.plist
# archive の構成。Beta = 最適化なし（TestFlight 用の既定・速い）／Release = 最適化つき（make release-optimized）。
# derivedData は構成ごとに使い回す（Release は今までの build/release のまま）
ARCH_CONF    ?= Beta
ifeq ($(ARCH_CONF),Release)
RELEASE_DD    = build/release
else
RELEASE_DD    = build/release-$(shell echo $(ARCH_CONF) | tr A-Z a-z)
endif
DESTINATION  ?= export
# ビルド番号（CFBundleVersion）: 「年月日.1時分」。上げるたびに増える。BUILD_NUMBER= で上書き可（make の中で変わらないよう1回だけ決める）
ifndef BUILD_NUMBER
BUILD_NUMBER := $(shell date +%Y%m%d.1%H%M)
endif

# API キー（Release.local.env から読む。環境変数でも渡せる）。値は表示しない
env_value = $(strip $(shell sed -n 's/^$(1)=//p' $(RELEASE_ENV) 2>/dev/null | tail -1))
ASC_KEY_ID    ?= $(call env_value,ASC_KEY_ID)
ASC_ISSUER_ID ?= $(call env_value,ASC_ISSUER_ID)
ASC_KEY_PATH  ?= $(call env_value,ASC_KEY_PATH)
ifeq ($(strip $(ASC_KEY_PATH)),)
ASC_KEY_PATH := $(HOME)/.appstoreconnect/private_keys/AuthKey_$(ASC_KEY_ID).p8
endif
ASC_KEY_PATH := $(patsubst ~/%,$(HOME)/%,$(ASC_KEY_PATH))
ifneq ($(and $(ASC_KEY_ID),$(ASC_ISSUER_ID),$(wildcard $(ASC_KEY_PATH))),)
AUTH_FLAGS = -authenticationKeyPath "$(ASC_KEY_PATH)" -authenticationKeyID $(ASC_KEY_ID) -authenticationKeyIssuerID $(ASC_ISSUER_ID)
endif

require-team:
	@test -n "$(TEAM)" || { echo "❌ Team ID がありません（$(CONF)/team-id か TEAM=XXXXXXXXXX）"; exit 1; }

require-asc-key:
	@test -n "$(ASC_KEY_ID)" -a -n "$(ASC_ISSUER_ID)" || { echo "ASC_KEY_ID / ASC_ISSUER_ID がありません。Release.example.env を見て Release.local.env を作ってください"; exit 1; }
	@test -f "$(ASC_KEY_PATH)" || { echo "API キーがありません: ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8"; exit 1; }

## キーチェーン → Secrets.xcconfig（gitignore）→ generate → archive。値は表示しない。無ければ失敗
archive: require-team require-asc-key $(PROJECT)/project.pbxproj
	@scripts/doctor.sh
	@umask 077; \
	cid=$$(security find-generic-password -s $(KC_SERVICE) -a client-id -w 2>/dev/null) && [ -n "$$cid" ] || { echo "❌ キーチェーンに $(KC_SERVICE) / client-id がありません（Access のサービストークン kakera-ios を入れてください）"; exit 1; }; \
	sec=$$(security find-generic-password -s $(KC_SERVICE) -a client-secret -w 2>/dev/null) && [ -n "$$sec" ] || { echo "❌ キーチェーンに $(KC_SERVICE) / client-secret がありません"; exit 1; }; \
	printf 'KAKERA_ACCESS_CLIENT_ID = %s\nKAKERA_ACCESS_CLIENT_SECRET = %s\n' "$$cid" "$$sec" > $(SECRETS); \
	echo "✅ $(SECRETS) を生成した（値は表示しない・gitignore 済み）"
	@mkdir -p build
	rm -rf $(ARCHIVE)
	@echo "ビルド番号 $(BUILD_NUMBER)・構成 $(ARCH_CONF) で archive します（xcodegen は project.yml かファイルの並びが変わったときだけ）"
	@BUILD_NUMBER=$(BUILD_NUMBER) CONF_NAME=$(ARCH_CONF) scripts/step.sh archive -- bash -c "xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(ARCH_CONF) \
	  -destination 'generic/platform=iOS' -derivedDataPath $(RELEASE_DD) -archivePath $(ARCHIVE) \
	  -allowProvisioningUpdates $(AUTH_FLAGS) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) archive > build/archive.log 2>&1" || true
	@grep -E '(error|warning):|ARCHIVE (SUCCEEDED|FAILED)' build/archive.log || true
	@grep -q 'ARCHIVE SUCCEEDED' build/archive.log || { echo "archive に失敗しました（全文は build/archive.log）"; exit 1; }
	@echo "できました: $(ARCHIVE)（ビルド $(BUILD_NUMBER)・$(ARCH_CONF)）。上げるなら make upload"

## 最適化つきの Release で archive する（測るとき・最適化版を確かめたいとき）
archive-optimized:
	$(MAKE) archive ARCH_CONF=Release

## .xcarchive から App Store Connect 向けの .ipa を build/export/ に書き出す（送らない）
export-testflight: require-team require-asc-key
	@test -d $(ARCHIVE) || { echo "$(ARCHIVE) がありません。先に make archive"; exit 1; }
	rm -rf $(EXPORT_DIR)
	@mkdir -p $(EXPORT_DIR)
	cp ExportOptions.plist $(EXPORT_PLIST)
	@plutil -replace teamID -string "$(TEAM)" $(EXPORT_PLIST)
	plutil -replace destination -string $(DESTINATION) $(EXPORT_PLIST)
	@bn=$$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' $(ARCHIVE)/Info.plist); \
	  stage=export; [ "$(DESTINATION)" = upload ] && stage=upload; \
	  BUILD_NUMBER=$$bn scripts/step.sh $$stage --nolock -- bash -c "xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportPath $(EXPORT_DIR) \
	  -exportOptionsPlist $(EXPORT_PLIST) -allowProvisioningUpdates $(AUTH_FLAGS) > build/export.log 2>&1" || true; \
	  grep -E '(error|warning):|EXPORT (SUCCEEDED|FAILED)|Upload|Uploaded|uploaded' build/export.log || true; \
	  grep -q 'EXPORT SUCCEEDED' build/export.log || { echo "export に失敗しました（全文は build/export.log）"; exit 1; }; \
	  if [ "$(DESTINATION)" = export ]; then ls -lh $(EXPORT_DIR)/*.ipa; else \
	    echo "App Store Connect へ上げました（処理が済むと TestFlight に出る）。Apple 側の処理を裏で見張ります（待たない・build/asc-watch.log）"; \
	    (nohup scripts/asc-watch.sh $$bn --since $$(date +%s) >> build/asc-watch.log 2>&1 &) ; fi

## API キーで App Store Connect へ上げる（先に make archive）。アプリのレコードは App Store Connect で先に作っておく
upload: require-asc-key
	$(MAKE) export-testflight DESTINATION=upload

# 既定は Beta（最適化なし）。最適化つきは make release-optimized
release: archive upload

release-optimized:
	$(MAKE) archive ARCH_CONF=Release
	$(MAKE) upload

icon:
	swift scripts/gen-icon.swift App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png

# 検証用の環境（build/fixture）は残す。消すなら rm -rf build/fixture（作り直しは make fixture）
clean:
	find build -mindepth 1 -maxdepth 1 ! -name fixture -exec rm -rf {} + 2>/dev/null || true
	rm -rf build-sim build-sim.log $(PROJECT) .build .swiftpm
	rm -f Secrets.xcconfig
