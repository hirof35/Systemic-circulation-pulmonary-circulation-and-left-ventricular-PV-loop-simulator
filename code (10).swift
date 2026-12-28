import SwiftUI
import Charts

struct CirculationChartView: View {
    @State private var engine = CardiopulmonaryEngine()
    private let timer = Timer.publish(every: 0.025, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                metricsBar
                pressureWaveformChart
                pvLoopChart
                presetButtons
                parameterSliders
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .onReceive(timer) { _ in
            engine.tickFrame()
        }
    }

    private var metricsBar: some View {
        HStack {
            metricItem("BP", String(format: "%.0f/%.0f", engine.sbp, engine.dbp), "mmHg")
            metricItem("PAP", String(format: "%.0f/%.0f", engine.spap, engine.dpap), "mmHg")
            metricItem("SV", String(format: "%.0f", engine.sv), "mL")
            metricItem("CO", String(format: "%.2f", engine.co), "L/m")
            metricItem("EF", String(format: "%.0f", engine.ef), "%")
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func metricItem(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold().monospacedDigit()).foregroundStyle(.blue)
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var pressureWaveformChart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("圧波形 (mmHg)")
                .font(.headline)

            Chart(engine.waveformPoints) { pt in
                LineMark(
                    x: .value("Sample", pt.index),
                    y: .value("Pressure", pt.pSA),
                    series: .value("Channel", "大動脈圧")
                )
                .foregroundStyle(.red)

                LineMark(
                    x: .value("Sample", pt.index),
                    y: .value("Pressure", pt.pLV),
                    series: .value("Channel", "左室圧")
                )
                .foregroundStyle(.cyan)

                LineMark(
                    x: .value("Sample", pt.index),
                    y: .value("Pressure", pt.pPA),
                    series: .value("Channel", "肺動脈圧")
                )
                .foregroundStyle(.purple)
            }
            .chartYScale(domain: 0...200)
            .frame(height: 220)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private var pvLoopChart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("左室圧容積ループ (PV Loop)")
                .font(.headline)

            Chart {
                // ESPVR参照線
                LineMark(
                    x: .value("Volume", engine.v0),
                    y: .value("Pressure", 0.0),
                    series: .value("Series", "ESPVR")
                )
                .foregroundStyle(.yellow.opacity(0.6))
                .lineStyle(StrokeStyle(dash: [5, 5]))

                LineMark(
                    x: .value("Volume", 220.0),
                    y: .value("Pressure", max(0, engine.emaxLV * (220.0 - engine.v0))),
                    series: .value("Series", "ESPVR")
                )
                .foregroundStyle(.yellow.opacity(0.6))
                .lineStyle(StrokeStyle(dash: [5, 5]))

                ForEach(engine.pvLoopPoints) { pt in
                    LineMark(
                        x: .value("Volume", pt.vLV),
                        y: .value("Pressure", pt.pLV),
                        series: .value("Series", "PVLoop")
                    )
                    .foregroundStyle(.cyan)
                }
            }
            .chartXScale(domain: 0...220)
            .chartYScale(domain: 0...200)
            .chartXAxisLabel("左室容積 (mL)")
            .chartYAxisLabel("左室圧 (mmHg)")
            .frame(height: 240)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private var presetButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                Button("正常") { engine.applyPreset("normal") }
                Button("心不全") { engine.applyPreset("hf") }
                Button("高血圧") { engine.applyPreset("htn") }
                Button("ショック") { engine.applyPreset("shock") }
                Button("肺高血圧") { engine.applyPreset("ph") }
            }
            .buttonStyle(.bordered)
        }
    }

    private var parameterSliders: some View {
        VStack(spacing: 12) {
            sliderRow("心拍数 (HR)", value: $engine.hr, range: 40...160, format: "%.0f bpm")
            sliderRow("左室収縮力 (Emax)", value: $engine.emaxLV, range: 0.6...4.5, format: "%.1f")
            sliderRow("体血管抵抗 (SVR)", value: $engine.svr, range: 0.4...2.2, format: "%.2f")
            sliderRow("肺血管抵抗 (PVR)", value: $engine.pvr, range: 0.05...0.8, format: "%.2f")
            sliderRow("有効循環血液量", value: $engine.stressedVolume, range: 800...1800, format: "%.0f mL")
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
