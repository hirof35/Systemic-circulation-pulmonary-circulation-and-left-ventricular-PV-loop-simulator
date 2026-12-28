package main

import (
	"encoding/json"
	"log"
	"math"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

type CardiopulmonaryModel struct {
	HR       float64
	EmaxLV   float64
	EminLV   float64
	EmaxRV   float64
	EminRV   float64
	V0       float64
	SVR      float64
	PVR      float64
	RValve   float64
	CSA      float64
	CSV      float64
	CPA      float64
	CPV      float64
	VLV      float64
	VSA      float64
	VSV      float64
	VRV      float64
	VPA      float64
	VPV      float64
	T        float64
}

func NewCardiopulmonaryModel() *CardiopulmonaryModel {
	return &CardiopulmonaryModel{
		HR:     75,
		EmaxLV: 2.5,
		EminLV: 0.06,
		EmaxRV: 0.6,
		EminRV: 0.03,
		V0:     10.0,
		SVR:    1.0,
		PVR:    0.15,
		RValve: 0.005,
		CSA:    1.5,
		CSV:    50.0,
		CPA:    4.0,
		CPV:    12.0,
		VLV:    120,
		VSA:    135,
		VSV:    850,
		VRV:    120,
		VPA:    60,
		VPV:    115,
	}
}

func (m *CardiopulmonaryModel) SetTotalStressedVolume(targetVol float64) {
	currentTotal := m.VLV + m.VSA + m.VSV + m.VRV + m.VPA + m.VPV
	diff := targetVol - currentTotal
	m.VSV = math.Max(100.0, m.VSV+diff)
}

func (m *CardiopulmonaryModel) ApplyPreset(name string) {
	type preset struct {
		hr, emax, svr, pvr, vol float64
	}
	presets := map[string]preset{
		"normal": {75, 2.5, 1.0, 0.15, 1300},
		"hf":     {95, 0.9, 1.35, 0.25, 1550},
		"htn":    {72, 2.8, 1.75, 0.15, 1300},
		"shock":  {135, 3.2, 1.5, 0.15, 900},
		"ph":     {88, 2.5, 1.0, 0.65, 1350},
	}
	p, ok := presets[name]
	if !ok {
		p = presets["normal"]
	}
	m.HR = p.hr
	m.EmaxLV = p.emax
	m.SVR = p.svr
	m.PVR = p.pvr
	m.SetTotalStressedVolume(p.vol)
}

func (m *CardiopulmonaryModel) activation(tInCycle, cycleDuration float64) float64 {
	tSys := 0.3 * math.Sqrt(cycleDuration)
	if tInCycle < tSys {
		return 0.5 * (1.0 - math.Cos(math.Pi*tInCycle/tSys))
	} else if tInCycle < 1.5*tSys {
		return 0.5 * (1.0 + math.Cos(2.0*math.Pi*(tInCycle-tSys)/tSys))
	}
	return 0.0
}

type Sample struct {
	T   float64 `json:"t"`
	PLV float64 `json:"pLV"`
	PSA float64 `json:"pSA"`
	PPA float64 `json:"pPA"`
	VLV float64 `json:"vLV"`
}

func (m *CardiopulmonaryModel) Step(dt float64) Sample {
	cycleDuration := 60.0 / m.HR
	tInCycle := math.Mod(m.T, cycleDuration)
	act := m.activation(tInCycle, cycleDuration)

	eLV := m.EminLV + (m.EmaxLV-m.EminLV)*act
	eRV := m.EminRV + (m.EmaxRV-m.EminRV)*act

	pLV := math.Max(0, eLV*(m.VLV-m.V0))
	pRV := math.Max(0, eRV*(m.VRV-m.V0))
	pSA := m.VSA / m.CSA
	pSV := m.VSV / m.CSV
	pPA := m.VPA / m.CPA
	pPV := m.VPV / m.CPV

	var qMitral, qAortic, qTricuspid, qPulmValve float64
	if pPV > pLV {
		qMitral = (pPV - pLV) / m.RValve
	}
	if pLV > pSA {
		qAortic = (pLV - pSA) / m.RValve
	}
	qSystemic := (pSA - pSV) / m.SVR
	if pSV > pRV {
		qTricuspid = (pSV - pRV) / m.RValve
	}
	if pRV > pPA {
		qPulmValve = (pRV - pPA) / m.RValve
	}
	qPulmonary := (pPA - pPV) / m.PVR

	m.VLV += (qMitral - qAortic) * dt
	m.VSA += (qAortic - qSystemic) * dt
	m.VSV += (qSystemic - qTricuspid) * dt
	m.VRV += (qTricuspid - qPulmValve) * dt
	m.VPA += (qPulmValve - qPulmonary) * dt
	m.VPV += (qPulmonary - qMitral) * dt
	m.T += dt

	return Sample{T: m.T, PLV: pLV, PSA: pSA, PPA: pPA, VLV: m.VLV}
}

type ControlMessage struct {
	Type   string   `json:"type"` // "params" | "preset"
	Name   string   `json:"name,omitempty"`
	HR     *float64 `json:"hr,omitempty"`
	EmaxLV *float64 `json:"emaxLV,omitempty"`
	SVR    *float64 `json:"svr,omitempty"`
	PVR    *float64 `json:"pvr,omitempty"`
	Vol    *float64 `json:"vol,omitempty"`
}

type StreamPayload struct {
	Sample Sample  `json:"sample"`
	EmaxLV float64 `json:"emaxLV"`
	V0     float64 `json:"v0"`
	SBP    float64 `json:"sbp"`
	DBP    float64 `json:"dbp"`
	SPAP   float64 `json:"spap"`
	DPAP   float64 `json:"dpap"`
	SV     float64 `json:"sv"`
	CO     float64 `json:"co"`
	EF     float64 `json:"ef"`
}

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
}

func handleWS(w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Println("upgrade error:", err)
		return
	}
	defer conn.Close()

	model := NewCardiopulmonaryModel()
	ctrlCh := make(chan ControlMessage, 16)
	doneCh := make(chan struct{})

	// 受信Goroutine（クライアントからのパラメータ変更）
	go func() {
		defer close(doneCh)
		for {
			_, msgBytes, err := conn.ReadMessage()
			if err != nil {
				return
			}
			var cm ControlMessage
			if err := json.Unmarshal(msgBytes, &cm); err == nil {
				select {
				case ctrlCh <- cm:
				default:
				}
			}
		}
	}()

	// 送信・演算Goroutine（25msごとに50ステップ=25ms分の物理時間を進める）
	ticker := time.NewTicker(25 * time.Millisecond)
	defer ticker.Stop()

	var writeMu sync.Mutex
	recent := make([]Sample, 0, 120)

	for {
		select {
		case <-doneCh:
			return
		case cm := <-ctrlCh:
			switch cm.Type {
			case "preset":
				model.ApplyPreset(cm.Name)
			case "params":
				if cm.HR != nil {
					model.HR = *cm.HR
				}
				if cm.EmaxLV != nil {
					model.EmaxLV = *cm.EmaxLV
				}
				if cm.SVR != nil {
					model.SVR = *cm.SVR
				}
				if cm.PVR != nil {
					model.PVR = *cm.PVR
				}
				if cm.Vol != nil {
					model.SetTotalStressedVolume(*cm.Vol)
				}
			}
		case <-ticker.C:
			const dt = 0.0005
			const steps = 50
			var last Sample
			for i := 0; i < steps; i++ {
				last = model.Step(dt)
			}

			recent = append(recent, last)
			if len(recent) > 120 {
				recent = recent[len(recent)-120:]
			}

			sbp, dbp := -1e9, 1e9
			spap, dpap := -1e9, 1e9
			edv, esv := -1e9, 1e9
			for _, s := range recent {
				if s.PSA > sbp {
					sbp = s.PSA
				}
				if s.PSA < dbp {
					dbp = s.PSA
				}
				if s.PPA > spap {
					spap = s.PPA
				}
				if s.PPA < dpap {
					dpap = s.PPA
				}
				if s.VLV > edv {
					edv = s.VLV
				}
				if s.VLV < esv {
					esv = s.VLV
				}
			}

			sv := math.Max(0, edv-esv)
			co := (sv * model.HR) / 1000.0
			ef := 0.0
			if edv > 0 {
				ef = (sv / edv) * 100.0
			}

			payload := StreamPayload{
				Sample: last,
				EmaxLV: model.EmaxLV,
				V0:     model.V0,
				SBP:    sbp,
				DBP:    dbp,
				SPAP:   spap,
				DPAP:   dpap,
				SV:     sv,
				CO:     co,
				EF:     ef,
			}

			writeMu.Lock()
			err := conn.WriteJSON(payload)
			writeMu.Unlock()
			if err != nil {
				return
			}
		}
	}
}

func main() {
	http.HandleFunc("/ws", handleWS)
	log.Println("WebSocket server listening on :8080/ws")
	log.Fatal(http.ListenAndServe(":8080", nil))
}
