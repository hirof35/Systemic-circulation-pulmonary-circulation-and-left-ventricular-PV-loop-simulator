import Foundation
import Observation

struct HemodynamicSample: Identifiable {
    let id = UUID()
    let index: Int
    let t: Double
    let pLV: Double
    let pSA: Double
    let pPA: Double
    let vLV: Double
}

@Observable
final class CardiopulmonaryEngine {
    var hr: Double = 75
    var emaxLV: Double = 2.5
    var eminLV: Double = 0.06
    var emaxRV: Double = 0.6
    var eminRV: Double = 0.03
    var v0: Double = 10.0

    var svr: Double = 1.0
    var pvr: Double = 0.15
    private let rValve: Double = 0.005

    private let cSA: Double = 1.5
    private let cSV: Double = 50.0
    private let cPA: Double = 4.0
    private let cPV: Double = 12.0

    private var vLV: Double = 120
    private var vSA: Double = 135
    private var vSV: Double = 850
    private var vRV: Double = 120
    private var vPA: Double = 60
    private var vPV: Double = 115
    private var t: Double = 0
    private var sampleCounter: Int = 0

    var stressedVolume: Double = 1300 {
        didSet {
            let currentTotal = vLV + vSA + vSV + vRV + vPA + vPV
            let diff = stressedVolume - currentTotal
            vSV = max(100, vSV + diff)
        }
    }

    private(set) var waveformPoints: [HemodynamicSample] = []
    private(set) var pvLoopPoints: [HemodynamicSample] = []

    private(set) var sbp: Double = 120
    private(set) var dbp: Double = 80
    private(set) var spap: Double = 25
    private(set) var dpap: Double = 10
    private(set) var sv: Double = 70
    private(set) var co: Double = 5.2
    private(set) var ef: Double = 58

    private let maxWavePoints = 120
    private let maxPVPoints = 90

    func applyPreset(_ preset: String) {
        switch preset {
        case "hf":
            hr = 95; emaxLV = 0.9; svr = 1.35; pvr = 0.25; stressedVolume = 1550
        case "htn":
            hr = 72; emaxLV = 2.8; svr = 1.75; pvr = 0.15; stressedVolume = 1300
        case "shock":
            hr = 135; emaxLV = 3.2; svr = 1.5; pvr = 0.15; stressedVolume = 900
        case "ph":
            hr = 88; emaxLV = 2.5; svr = 1.0; pvr = 0.65; stressedVolume = 1350
        default:
            hr = 75; emaxLV = 2.5; svr = 1.0; pvr = 0.15; stressedVolume = 1300
        }
    }

    private func activation(tInCycle: Double, cycleDuration: Double) -> Double {
        let tSys = 0.3 * sqrt(cycleDuration)
        if tInCycle < tSys {
            return 0.5 * (1.0 - cos(.pi * tInCycle / tSys))
        } else if tInCycle < 1.5 * tSys {
            return 0.5 * (1.0 + cos(2.0 * .pi * (tInCycle - tSys) / tSys))
        }
        return 0.0
    }

    private func stepOnce(dt: Double) -> (pLV: Double, pSA: Double, pPA: Double, vLV: Double) {
        let cycleDuration = 60.0 / max(30.0, hr)
        let tInCycle = t.truncatingRemainder(dividingBy: cycleDuration)
        let act = activation(tInCycle: tInCycle, cycleDuration: cycleDuration)

        let eLV = eminLV + (emaxLV - eminLV) * act
        let eRV = eminRV + (emaxRV - eminRV) * act

        let pLV = max(0, eLV * (vLV - v0))
        let pRV = max(0, eRV * (vRV - v0))
        let pSA = vSA / cSA
        let pSV = vSV / cSV
        let pPA = vPA / cPA
        let pPV = vPV / cPV

        let qMitral = pPV > pLV ? (pPV - pLV) / rValve : 0
        let qAortic = pLV > pSA ? (pLV - pSA) / rValve : 0
        let qSystemic = (pSA - pSV) / svr
        let qTricuspid = pSV > pRV ? (pSV - pRV) / rValve : 0
        let qPulmValve = pRV > pPA ? (pRV - pPA) / rValve : 0
        let qPulmonary = (pPA - pPV) / pvr

        vLV += (qMitral - qAortic) * dt
        vSA += (qAortic - qSystemic) * dt
        vSV += (qSystemic - qTricuspid) * dt
        vRV += (qTricuspid - qPulmValve) * dt
        vPA += (qPulmValve - qPulmonary) * dt
        vPV += (qPulmonary - qMitral) * dt
        t += dt

        return (pLV, pSA, pPA, vLV)
    }

    func tickFrame(steps: Int = 50, dt: Double = 0.0005) {
        var last = (pLV: 0.0, pSA: 80.0, pPA: 15.0, vLV: 120.0)
        for _ in 0..<steps {
            last = stepOnce(dt: dt)
        }

        sampleCounter += 1
        let sample = HemodynamicSample(
            index: sampleCounter,
            t: t,
            pLV: last.pLV,
            pSA: last.pSA,
            pPA: last.pPA,
            vLV: last.vLV
        )

        waveformPoints.append(sample)
        if waveformPoints.count > maxWavePoints {
            waveformPoints.removeFirst(waveformPoints.count - maxWavePoints)
        }

        pvLoopPoints.append(sample)
        if pvLoopPoints.count > maxPVPoints {
            pvLoopPoints.removeFirst(pvLoopPoints.count - maxPVPoints)
        }

        updateMetrics()
    }

    private func updateMetrics() {
        guard !waveformPoints.isEmpty else { return }
        sbp = waveformPoints.map(\.pSA).max() ?? 0
        dbp = waveformPoints.map(\.pSA).min() ?? 0
        spap = waveformPoints.map(\.pPA).max() ?? 0
        dpap = waveformPoints.map(\.pPA).min() ?? 0

        let edv = waveformPoints.map(\.vLV).max() ?? 0
        let esv = waveformPoints.map(\.vLV).min() ?? 0
        sv = max(0, edv - esv)
        co = (sv * hr) / 1000.0
        ef = edv > 0 ? (sv / edv) * 100.0 : 0
    }
}
