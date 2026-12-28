import Foundation
import Security

extension AppUpdater {
    // The certificate comes from the installed bundle, never from the download.
    func verifyReleaseSignature(at url: URL, identifier: String) throws {
        let pin = bundleURL.appendingPathComponent("Contents/Resources/MnevoRelease.cer")
        guard let expected = try? Data(contentsOf: pin),
            let signer = Self.verifiedSigner(at: url, identifier: identifier),
            SecCertificateCopyData(signer) as Data == expected
        else {
            throw MnevoError(
                message:
                    "This update doesn’t have Mnevo’s release signature. Your app hasn’t changed.")
        }
    }

    private static func verifiedSigner(at url: URL, identifier: String) -> SecCertificate? {
        var code: SecStaticCode?
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess,
            SecCodeCopySigningInformation(
                code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess,
            let fields = info as? [String: Any],
            fields[kSecCodeInfoIdentifier as String] as? String == identifier,
            let chain = fields[kSecCodeInfoCertificates as String] as? [SecCertificate]
        else { return nil }
        return chain.first
    }

    // Only the explicit Apple Development build uses the local keychain.
    func signLocalUpdate(at candidate: URL) throws {
        let identifier = "dev.kxrxh.mnevo"
        let failure = MnevoError(
            message:
                "Couldn’t sign the update with the original Apple Development identity. Check Keychain and try again. Your app hasn’t changed."
        )
        var name: CFString?
        guard let original = Self.verifiedSigner(at: bundleURL, identifier: identifier),
            SecCertificateCopyCommonName(original, &name) == errSecSuccess, let name,
            (name as String).hasPrefix("Apple Development:")
        else { throw failure }
        do {
            try Self.run(
                "/usr/bin/plutil",
                [
                    "-insert", "MnevoLocalSigning", "-bool", "YES",
                    candidate.appendingPathComponent("Contents/Info.plist").path,
                ])
            try Self.run(
                "/usr/bin/codesign",
                [
                    "--force", "--sign", name as String, "--options", "runtime", "--timestamp=none",
                    candidate.path,
                ], timeout: 120)
        } catch { throw failure }
        guard let replacement = Self.verifiedSigner(at: candidate, identifier: identifier),
            SecCertificateCopyData(original) as Data == SecCertificateCopyData(replacement) as Data
        else { throw failure }
    }
}
