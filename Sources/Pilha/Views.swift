import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: Barra de menus

struct BarIcon: View {
    let phone: Reading?
    let watch: Reading?

    var body: some View {
        HStack(spacing: 7) {
            item("smartphone", phone)
            if watch != nil { item("watch.analog", watch) }
        }
        .foregroundStyle(.black)
        .fixedSize()
        .frame(height: 18)
    }

    private func item(_ symbol: String, _ r: Reading?) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
            if let r {
                Text("\(r.percent)").font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                if r.charging { Image(systemName: "bolt.fill").font(.system(size: 8)) }
            }
        }
        .opacity(r?.isStale() == true ? 0.45 : 1)
    }

    /// Imagem "template": o sistema pinta conforme o tema e o papel de parede.
    @MainActor var image: NSImage {
        let r = ImageRenderer(content: self)
        r.scale = 2
        let i = r.nsImage ?? NSImage()
        i.isTemplate = true
        i.accessibilityDescription = [phone.map { "Celular \($0.percent)%" }, watch.map { "Relógio \($0.percent)%" }]
            .compactMap { $0 }.joined(separator: ", ")
        return i
    }
}

// MARK: Painel

struct Panel: View {
    let store: Store
    @State private var showCode = false
    @State private var login = LoginItem.on

    var body: some View {
        VStack(spacing: 0) {
            if store.phone != nil, !showCode {
                TimelineView(.everyMinute) { t in
                    LifeCard(life: store.life, size: .large, now: t.date)
                }
                .frame(height: 360)
            } else {
                PairView(code: store.pairCode)
            }
            if let p = store.problem ?? store.moneyProblem {
                Label(p, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
            Divider()
            HStack {
                if store.paired {
                    Button(showCode ? "Voltar" : "Mostrar código") {
                        store.refreshPairCode()
                        showCode.toggle()
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
                if store.paired, !showCode, !store.moneyConnected {
                    Button(store.moneyBusy ? "Aguardando o navegador…" : "Conectar finanças") { store.connectMoney() }
                        .buttonStyle(.borderless).disabled(store.moneyBusy)
                    Spacer()
                }
                Menu {
                    Toggle("Avisar com 20% ou menos", isOn: Binding(get: { store.alerts }, set: { store.alerts = $0 }))
                    Toggle("Resumo da manhã", isOn: Binding(get: { store.morning }, set: { store.morning = $0 }))
                    Toggle("Abrir ao iniciar o Mac", isOn: $login)
                    if store.moneyConnected {
                        Divider()
                        Toggle("Ocultar valores", isOn: Binding(get: { store.moneyHidden }, set: { store.moneyHidden = $0 }))
                        Button("Desconectar Minhas Finanças") { store.disconnectMoney() }
                    }
                    if store.paired {
                        Divider()
                        Button("Desconectar celular") { store.forget(); showCode = false }
                    }
                    Divider()
                    Button("Sair do Aracê") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "gearshape")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Ajustes")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 344)
        .onChange(of: login) { LoginItem.on = login; login = LoginItem.on }
        .onAppear { login = LoginItem.on; store.refreshPairCode(); store.refreshMoney() }
    }
}

struct PairView: View {
    let code: String

    var body: some View {
        VStack(spacing: 12) {
            Text("Conectar o celular").font(.headline)
            if let qr { Image(nsImage: qr).interpolation(.none).resizable()
                .frame(width: 150, height: 150).padding(10)
                .background(.white, in: .rect(cornerRadius: 12))
                .accessibilityLabel("Código QR de conexão") }
            Text("Abra o Aracê no celular, toque em Conectar ao Mac e leia este código. Os dois precisam estar no mesmo Wi-Fi.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Copiar código") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
            }
        }
        .padding(18)
    }

    private var qr: NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(code.utf8)
        guard let o = f.outputImage, let cg = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: cg, size: o.extent.size)
    }
}
