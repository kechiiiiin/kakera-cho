# かけら帳（kakera-cho）iOS — よく使う手順（便り tayori/ios と同じ組み立て）
#
# ---- 小さな直しを数分で確かめる（ふだんはこれだけ） ----
#   make fixture    置いておく検証用の環境を作る（作り直しも同じ・冪等）。ios/build/fixture/ に検証用のかけら帳と港の D1・擬似写真、
#                   専用のシミュレータ Kakera-Fixture（写真・予定・軌跡入り）。啓輔さんの .wrangler/state には触らない
#   make dev-up     検証用のかけら帳（:4321）と港（:8793）を裏で立てる（二重には立てない）。make dev-down で止める・make dev-status
#   make shot DATE=2026-11-27 [NAME=名前] [ARGS="-kakeraScrollTo map"] [WAIT=秒]
#                   差分ビルド → 入れ直し → 「今日」を DATE にして開き → build/shot-NAME.png。XCUITest は使わない
#   make unit       単体テスト。App/Core（画面に依らない決まり）を Mac で直接 swift test（シミュレータを起こさない・十数秒）。make test も同じ
#   make down       作業の終わりに必ず。検証用のサーバーとシミュレータを止める（起動したままだとメモリを持ち続ける）
#   make doctor     Mac の混み具合。ビルドの前にも自動で出る。⚠️ が出たら10分待たずに報告して止まる
#   make unit-sim   今までの単体テスト（Tests/ の XCTest 全部をシミュレータで。UIKit・画面に触る分も入る）。配布前や画面の決まりを直したとき
#
# ---- そのほか ----
#   make generate   xcodegen で .xcodeproj を作る（生成物はコミットしない）。全画面 SwiftUI（WebView は使わない・かけら帳ネイティブ化設計）
#   make fixtures   Swift に移した決まりの期待値を Web の関数（src/lib）から書き出す（Tests/Fixtures/rules.json・コミットする）
#   make roundtrip  本番の全かけらの本文を読み取りだけで取り出し（wrangler d1 execute --remote の SELECT・build/ に置く・gitignore）、
#                   書く欄に入れて触らずに出すと1文字も変わらないことを XCTest で確かめる
#   make sim        シミュレータ向けにビルドだけ通す（Team ID 不要・アドホック署名・arm64 だけ）
#   make run-local  シミュレータ Kakera-iPhone で起動し、ローカルの Worker（かけら帳 :4321・港 :8793）に向ける
#   make shots-all  UI テストを全部（XCUITest・配布前だけ）。make fixture → make dev-up の後に。Kakera-Fixture と検証用のサーバーに向け、
#                   開く日は各テストが -kakeraDate で固定する。1つずつは shots / shots-photos / shots-groups / shots-events /
#                   shots-chizu / shots-tsuki / shots-kiseki / shots-c2、または make shots-one T=DayPageShots[/testDayPage]
#   make run-local-minato-prod  かけら帳はローカル・港は本番（読むだけ。トークンはアプリのキーチェーンに入っていること）
#   make archive    TestFlight 向けアーカイブ（Release・自動署名）。サービストークンをこの Mac のキーチェーンから埋め込む
#   make export-testflight  .ipa を build/export/ に書き出す（送らない）
#   make upload     API キーで App Store Connect へ上げる（Release.local.env と .p8 が要る）
#   make release    archive → upload（ビルド番号は日時で自動）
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
# 検証用のシミュレータ（make fixture が作る・写真と予定入り）。shot・unit・shots-* はこれを使う
SIM       ?= Kakera-Fixture
LOCAL_KAKERA = http://127.0.0.1:4321
LOCAL_MINATO = http://127.0.0.1:8793
APP     = build-sim/Build/Products/Debug-iphonesimulator/Kakera.app

ARCHIVE = build/Kakera.xcarchive
# サービストークンの出どころ（ビルドする Mac のキーチェーン。読むだけで書き込まない）
KC_SERVICE ?= kakera-token
SECRETS = Secrets.xcconfig

.PHONY: fixture dev-up dev-down dev-status down doctor sim-reaper-plist install-sim-reaper uninstall-sim-reaper shot unit unit-sim app shots shots-photos shots-events shots-chizu \
	shots-tsuki shots-kiseki shots-c2 shots-groups shots-one shots-all require-dev generate test fixtures roundtrip sim run-local run-local-minato-prod icon clean archive upload \
	export-testflight release require-team require-asc-key require-sim FORCE

# ---------------- 生成とビルド（変わったときだけ） ----------------
# .xcodeproj は project.yml かファイルの並び（足した・消した）が変わったときだけ作り直す（中身の変更では作り直さない）
build/.srclist: FORCE
	@mkdir -p build
	@find App Tests UITests -type f | sort > $@.tmp; if cmp -s $@.tmp $@; then rm $@.tmp; else mv $@.tmp $@; fi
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
	@set -o pipefail; $(XCB) -scheme $(SCHEME) build 2>&1 | tee build/app-build.log | grep -E '(error|warning):|BUILD (SUCCEEDED|FAILED)' | grep -v 'BUILD SUCCEEDED' || true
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
# Mac の混み具合（メモリの出し入れ・多く持っているもの・同時に動く重い処理）。app / shot / sim / unit-sim / shots の前にも自動で出る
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
	@SIM=$(SIM) DATE="$(DATE)" NAME="$(NAME)" ARGS="$(ARGS)" WAIT="$(WAIT)" scripts/shot.sh

# 単体テスト（Mac で直接）。ios/Package.swift が App/Core をモジュール Kakera としてビルドし、Tests/ の XCTest を回す
# （書く欄の往復・モザイクの JPEG・地図のカメラのように UIKit や画面の型に触るものは #if os(iOS) で unit-sim だけ）。
# --build-system native: 既定の swiftbuild より no-op 11秒→6秒・1行変更 18秒→11秒（2026-11-29 計測）。native が無くなったら外す
unit:
	@mkdir -p build
	@set -o pipefail; swift test --build-system native --scratch-path .build 2>&1 | tee build/unit.log | \
	  grep -E "error:|Executed [0-9]+ tests|with [1-9][0-9]* failures"
test: unit

# 今までの単体テスト（シミュレータ・スキーム Kakera のテストは KakeraTests だけ。UI テストはスキーム KakeraShots）
UNIT_SIM = $(SIM)
unit-sim: $(PROJECT)/project.pbxproj
	@mkdir -p build
	@scripts/doctor.sh
	@xcrun simctl list devices | grep -q "$(UNIT_SIM) (" || xcrun simctl create "$(UNIT_SIM)" "$(PHONE_TYPE)" > /dev/null
	@set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=iOS Simulator,name=$(UNIT_SIM)' \
	  -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=- -only-testing:KakeraTests test 2>&1 | tee build/test.log | \
	  grep -E "(error|warning):|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)"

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
	@set -o pipefail; TEST_RUNNER_KAKERA_BODIES="$(CURDIR)/$(BODIES)" xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
	  -destination 'platform=iOS Simulator,name=$(PHONE_SIM)' -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=- \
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

# ---------------- UI テスト（XCUITest・配布前にまとめて） ----------------
# 向け先は make fixture の検証用の環境だけ: シミュレータ Kakera-Fixture・make dev-up で立てたかけら帳 :4321・港 :8793。
# 開く日は各テストが -kakeraDate で固定する（今日の日付に左右されない）。テストの中で D1 を入れ替えない（足したもの・外した印だけ後始末）。
# 一度だけ build-for-testing し（UI テストか App が変わったときだけ）、test-without-building で回す。KAKERA_SHOTS は TEST_RUNNER_ で渡る
UITEST_SRC := $(shell find UITests -type f 2>/dev/null)
SHOTS_XCB  = xcodebuild -project $(PROJECT) -scheme KakeraShots $(DEST) -configuration Debug -derivedDataPath build-sim CODE_SIGN_IDENTITY=-
SHOTS_RUN  = TEST_RUNNER_KAKERA_SHOTS="$(CURDIR)/build" $(SHOTS_XCB) -parallel-testing-enabled NO test-without-building
SHOTS_GREP = grep -E "(error):|XCTAssert|Test Case .*(passed|failed)|Executed [0-9]+ tests|TEST (EXECUTE )?(SUCCEEDED|FAILED)"
PRIV       = xcrun simctl privacy "$(SIM)"

require-dev:
	@curl -s -o /dev/null --max-time 20 "$(LOCAL_KAKERA)/api/kakera?date=2026-11-27" || { echo "❌ かけら帳（:4321）が動いていません。先に make dev-up"; exit 1; }
	@curl -s -o /dev/null --max-time 20 $(LOCAL_MINATO)/ || { echo "❌ 港（:8793）が動いていません。先に make dev-up"; exit 1; }
	@xcrun simctl list devices booted | grep -q "$(SIM) (" || { xcrun simctl boot "$(SIM)"; xcrun simctl bootstatus "$(SIM)" -b > /dev/null; }

build/.shots-built: $(PROJECT)/project.pbxproj $(APP_SRC) $(UITEST_SRC) | require-sim
	@mkdir -p build
	@scripts/doctor.sh
	@set -o pipefail; $(SHOTS_XCB) build-for-testing 2>&1 | tee build/shots-build.log | grep -E '(error|warning):|TEST BUILD (SUCCEEDED|FAILED)' | grep -v 'SUCCEEDED' || true
	@grep -q 'TEST BUILD SUCCEEDED' build/shots-build.log || { echo "❌ UI テストのビルドに失敗（build/shots-build.log）"; exit 1; }
	@touch $@

# shots-one T=DayPageShots（クラスか クラス/テスト）: 1つだけ回す
shots-one: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/$(T) 2>&1 | tee build/shots-one.log | $(SHOTS_GREP)

# 1日のページの一覧・場所とかけらの追加と削除（stage1-*.png）
shots: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageShots 2>&1 | tee build/shots.log | $(SHOTS_GREP)

# 写真（stage2-*.png）。許可を取り消して理由の案内から許可する道も通し、最後に許可へ戻す
shots-photos: build/.shots-built require-dev
	-@$(PRIV) reset photos $(BUNDLE) 2>/dev/null
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPagePhotoShots 2>&1 | tee build/shots-photos.log | $(SHOTS_GREP); \
	  r=$$?; $(PRIV) grant photos $(BUNDLE); exit $$r

# 写真のまとまり（photos2-*.png）
shots-groups: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPagePhotoGroupShots 2>&1 | tee build/shots-groups.log | $(SHOTS_GREP)

# 予定（stage3-*.png）: 取り消し → 許可の道、拒否の画面、最後に許可へ戻す
shots-events: build/.shots-built require-dev
	-@$(PRIV) reset calendar $(BUNDLE) 2>/dev/null
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageEventShots/testEvents 2>&1 | tee build/shots-events.log | $(SHOTS_GREP); \
	  r=$$?; $(PRIV) revoke calendar $(BUNDLE); \
	  $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageEventShots/testDenied 2>&1 | tee build/shots-events-denied.log | $(SHOTS_GREP); \
	  r2=$$?; $(PRIV) grant calendar $(BUNDLE); [ $$r = 0 ] && [ $$r2 = 0 ]

# 地図・訪問（stage4-*.png）。位置の許可は取り消してから（設定の理由 → 使用中のみ → 常に を通す）
shots-chizu: build/.shots-built require-dev
	-@$(PRIV) reset location $(BUNDLE) 2>/dev/null
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageChizuShots 2>&1 | tee build/shots-chizu.log | $(SHOTS_GREP)

# 月カレンダー・検索・書き出し（stage5-*.png・nokibun-*.png）
shots-tsuki: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageTsukiShots 2>&1 | tee build/shots-tsuki.log | $(SHOTS_GREP)

# 移動の軌跡（track-*.png）
shots-kiseki: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageKisekiShots 2>&1 | tee build/shots-kiseki.log | $(SHOTS_GREP)

# 見た目の刷新 C 丸（c2-*.png・dock2-*.png）
shots-c2: build/.shots-built require-dev
	@set -o pipefail; $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageC2Shots 2>&1 | tee build/shots-c2.log | $(SHOTS_GREP)

# 全部（配布前）: 位置の許可を取り消して、拒否の画面（testDenied）以外を1回で回す → カレンダーを拒否にして testDenied → 許可へ戻す。
# 写真・カレンダーの許可の道（取り消し → 理由 → 許可）は shots-photos / shots-events で通す（ここでは許可済みのまま）
shots-all: build/.shots-built require-dev
	-@$(PRIV) reset location $(BUNDLE) 2>/dev/null
	@start=$$(date +%s); set -o pipefail; \
	  $(SHOTS_RUN) -skip-testing:KakeraUITests/DayPageEventShots/testDenied 2>&1 | tee build/shots-all.log | $(SHOTS_GREP); r=$$?; \
	  $(PRIV) revoke calendar $(BUNDLE); \
	  $(SHOTS_RUN) -only-testing:KakeraUITests/DayPageEventShots/testDenied 2>&1 | tee build/shots-all-denied.log | $(SHOTS_GREP); r2=$$?; \
	  $(PRIV) grant calendar $(BUNDLE); \
	  echo "UI テスト全部: $$(( $$(date +%s) - start )) 秒"; [ $$r = 0 ] && [ $$r2 = 0 ]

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
RELEASE_DD    = build/release
DESTINATION  ?= export
# ビルド番号（CFBundleVersion）: 「年月日.1時分」。上げるたびに増える。BUILD_NUMBER= で上書き可
BUILD_NUMBER ?= $(shell date +%Y%m%d.1%H%M)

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
archive: require-team require-asc-key
	@scripts/doctor.sh
	@umask 077; \
	cid=$$(security find-generic-password -s $(KC_SERVICE) -a client-id -w 2>/dev/null) && [ -n "$$cid" ] || { echo "❌ キーチェーンに $(KC_SERVICE) / client-id がありません（Access のサービストークン kakera-ios を入れてください）"; exit 1; }; \
	sec=$$(security find-generic-password -s $(KC_SERVICE) -a client-secret -w 2>/dev/null) && [ -n "$$sec" ] || { echo "❌ キーチェーンに $(KC_SERVICE) / client-secret がありません"; exit 1; }; \
	printf 'KAKERA_ACCESS_CLIENT_ID = %s\nKAKERA_ACCESS_CLIENT_SECRET = %s\n' "$$cid" "$$sec" > $(SECRETS); \
	echo "✅ $(SECRETS) を生成した（値は表示しない・gitignore 済み）"
	xcodegen generate
	@mkdir -p build
	rm -rf $(ARCHIVE)
	@echo "ビルド番号 $(BUILD_NUMBER) で archive します"
	@set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release \
	  -destination 'generic/platform=iOS' -derivedDataPath $(RELEASE_DD) -archivePath $(ARCHIVE) \
	  -allowProvisioningUpdates $(AUTH_FLAGS) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) archive 2>&1 \
	  | tee build/archive.log | grep -E '(error|warning):|ARCHIVE (SUCCEEDED|FAILED)' ; \
	  grep -q 'ARCHIVE SUCCEEDED' build/archive.log || { echo "archive に失敗しました（全文は build/archive.log）"; exit 1; }
	@echo "できました: $(ARCHIVE)（ビルド $(BUILD_NUMBER)）。上げるなら make upload"

## .xcarchive から App Store Connect 向けの .ipa を build/export/ に書き出す（送らない）
export-testflight: require-team require-asc-key
	@test -d $(ARCHIVE) || { echo "$(ARCHIVE) がありません。先に make archive"; exit 1; }
	rm -rf $(EXPORT_DIR)
	@mkdir -p $(EXPORT_DIR)
	cp ExportOptions.plist $(EXPORT_PLIST)
	@plutil -replace teamID -string "$(TEAM)" $(EXPORT_PLIST)
	plutil -replace destination -string $(DESTINATION) $(EXPORT_PLIST)
	@set -o pipefail; xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportPath $(EXPORT_DIR) \
	  -exportOptionsPlist $(EXPORT_PLIST) -allowProvisioningUpdates $(AUTH_FLAGS) 2>&1 \
	  | tee build/export.log | grep -E '(error|warning):|EXPORT (SUCCEEDED|FAILED)|Upload|Uploaded|uploaded' ; \
	  grep -q 'EXPORT SUCCEEDED' build/export.log || { echo "export に失敗しました（全文は build/export.log）"; exit 1; }
	@if [ "$(DESTINATION)" = export ]; then ls -lh $(EXPORT_DIR)/*.ipa; else echo "App Store Connect へ上げました（処理が済むと TestFlight に出る）"; fi

## API キーで App Store Connect へ上げる（先に make archive）。アプリのレコードは App Store Connect で先に作っておく
upload: require-asc-key
	$(MAKE) export-testflight DESTINATION=upload

release: archive upload

icon:
	swift scripts/gen-icon.swift App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png

# 検証用の環境（build/fixture）は残す。消すなら rm -rf build/fixture（作り直しは make fixture）
clean:
	find build -mindepth 1 -maxdepth 1 ! -name fixture -exec rm -rf {} + 2>/dev/null || true
	rm -rf build-sim build-sim.log $(PROJECT) .build .swiftpm
	rm -f Secrets.xcconfig
