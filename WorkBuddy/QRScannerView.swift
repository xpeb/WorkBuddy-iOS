import AVFoundation
import SwiftUI
import UIKit

// MARK: - 扫码页

struct QRScannerView: View {

    let onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var handled = false
    @State private var permissionDenied = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            QRCaptureView(onCode: { code in
                guard !handled else { return }
                handled = true
                onCode(code)
                dismiss()
            }, onPermissionDenied: {
                permissionDenied = true
            })
            .ignoresSafeArea()

            dimming
                .allowsHitTesting(false)

            reticle

            VStack {
                topBar
                Spacer()
                instructions
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 44)

            if permissionDenied {
                permissionCard
            }
        }
        .statusBarHidden()
    }

    // MARK: 覆盖元素

    private var dimming: some View {
        Rectangle()
            .fill(Color.black.opacity(0.42))
            .mask {
                Rectangle()
                    .overlay {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .frame(width: 252, height: 252)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
            }
            .ignoresSafeArea()
    }

    private var reticle: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .stroke(Color.white.opacity(0.92), lineWidth: 2.5)
            .frame(width: 252, height: 252)
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 8)
                    .blur(radius: 6)
            }
            .allowsHitTesting(false)
    }

    private var topBar: some View {
        HStack {
            Text("扫描二维码")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    private var instructions: some View {
        VStack(spacing: 6) {
            Text("对准 WorkBuddy 网关二维码")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
            Text("支持 http:// 地址或 192.168.x.x:8788 形式")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
    }

    private var permissionCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.badge.ellipsis")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.white)
            Text("没有相机权限")
                .font(.headline)
                .foregroundStyle(.white)
            Text("请在 设置 → WorkBuddy → 相机 中允许访问，或手动输入服务器地址。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
            Button {
                openSystemSettings()
            } label: {
                Text("打开系统设置")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(.white, in: Capsule())
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: 300)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(24)
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        Task { @MainActor in
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }
}

// MARK: - 相机预览

struct QRCaptureView: UIViewRepresentable {

    let onCode: (String) -> Void
    let onPermissionDenied: () -> Void

    func makeCoordinator() -> QRScannerCoordinator { QRScannerCoordinator() }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        context.coordinator.onCode = onCode
        context.coordinator.onPermissionDenied = onPermissionDenied
        context.coordinator.configure(preview: view)
        context.coordinator.start()
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewView, coordinator: QRScannerCoordinator) {
        coordinator.stop()
        coordinator.onCode = nil
        coordinator.onPermissionDenied = nil
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

final class QRScannerCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.minis.workbuddy.qr")
    private var configured = false
    private var delivered = false

    var onCode: ((String) -> Void)?
    var onPermissionDenied: (() -> Void)?

    func configure(preview: PreviewView) {
        preview.previewLayer.session = session
        preview.previewLayer.videoGravity = .resizeAspectFill

        guard !configured else { return }
        configured = true

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }

        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        session.commitConfiguration()
    }

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            guard granted else {
                DispatchQueue.main.async { self.onPermissionDenied?() }
                return
            }
            self.queue.async {
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !delivered,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue,
              !value.isEmpty
        else { return }
        delivered = true
        onCode?(value)
    }
}
