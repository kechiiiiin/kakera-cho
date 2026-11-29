import CoreLocation
import CryptoKit
import MapKit
import SwiftUI

// 移動の軌跡（かけら帳1日のページ設計「追加: 移動の軌跡」・2026-11-28）: 大きな位置の変化（significant location change）と
// 訪問（CLVisit）の点を、Web の POST /api/track（src/pages/api/track.ts・src/lib/kakera/track.ts）にまとめて送る。
// 送れなければ端末の UserDefaults に溜めて、次に前に出たとき送る（訪問 Houmon.swift と同じ作り）。
// 二重にしない: 点の id（ULID）を時刻と位置から決めて作る。同じ点が二度届いても同じ id になり、サーバは同じ id を黙って飛ばす。
// 控え（kakera-data）と書き出しには入らない（Web 側で載せない）。

// MARK: - 地図の中身（1日のページの地図と全画面の地図で同じもの）

@MainActor
enum ChizuContent {
    /// 軌跡がある日（2点以上）は軌跡を太い朱の線で描き、ピン同士の直線は描かない。無い日はピン同士を細い墨の線で結ぶ（今のまま）。
    /// dots（住所の形の自動記録）は番号なしの小さな点で出すだけ（線には加えない）
    @MapContentBuilder
    static func content(pins: [ChizuPin], track: [TrackPoint], dots: [ChizuDot] = [], pinSize: CGFloat = 22) -> some MapContent {
        if track.count >= 2 {
            MapPolyline(coordinates: track.map(\.coordinate))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        } else if pins.count >= 2 {
            MapPolyline(coordinates: pins.map(\.coordinate))
                .stroke(Theme.ink.opacity(0.7), lineWidth: 2)
        }
        ForEach(dots) { d in
            Annotation("", coordinate: d.coordinate, anchor: .center) {
                ChizuSmallDot()
            }
            .annotationTitles(.hidden)
        }
        ForEach(pins) { p in
            Annotation(p.title, coordinate: p.coordinate, anchor: .center) {
                PinNumber(number: p.number, size: pinSize)
                    .accessibilityIdentifier("pin-\(p.number)")
            }
            .annotationTitles(.hidden)
        }
    }

    /// 地図を作り直す鍵（ピン・軌跡・点の中身が変わったら変わる）
    static func identity(pins: [ChizuPin], track: [TrackPoint], dots: [ChizuDot] = []) -> String {
        pins.map { "\($0.itemID)@\($0.lat),\($0.lng)" }.joined(separator: "|") + "#" + track.map(\.id).joined(separator: ",") +
            "%" + dots.map(\.id).joined(separator: ",")
    }

    /// 地図の下の一行: 軌跡の移動距離と港の歩数（どちらかが無ければその分だけ）。軌跡が無い日は出さない（今のまま）
    static func summary(track: [TrackPoint], steps: String?) -> String? {
        guard track.count >= 2 else { return nil }
        return (["移動 " + Kiseki.distanceLabel(Kiseki.distanceMeters(track))] + [steps].compactMap { $0 }).joined(separator: "・")
    }
}

/// 全画面の地図（指で動かせる・拡大できる・閉じられる）
struct ChizuFullScreen: View {
    let pins: [ChizuPin]
    let dots: [ChizuDot]
    let track: [TrackPoint]
    let summary: String?
    @State private var position: MapCameraPosition
    @Environment(\.dismiss) private var dismiss

    init(pins: [ChizuPin], dots: [ChizuDot] = [], track: [TrackPoint], summary: String?, camera: MapCameraPosition) {
        self.pins = pins
        self.dots = dots
        self.track = track
        self.summary = summary
        _position = State(initialValue: camera)
    }

    var body: some View {
        Map(position: $position) { ChizuContent.content(pins: pins, track: track, dots: dots, pinSize: 26) }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .ignoresSafeArea(edges: .bottom)
            .accessibilityIdentifier("chizuFull")
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text("きょうの地図").font(Theme.gothic(15, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("閉じる") { dismiss() }
                            .buttonStyle(LinkButtonStyle(color: Theme.accent))
                            .accessibilityIdentifier("chizuClose")
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    if let summary {
                        Text(summary).pageSub().frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18).padding(.bottom, 8)
                    }
                    Rule()
                }
                .background(Theme.paper.ignoresSafeArea(edges: .top))
            }
    }
}
