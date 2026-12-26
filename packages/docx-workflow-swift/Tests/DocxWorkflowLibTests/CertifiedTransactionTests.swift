// CertifiedTransactionTests — macdoc#137 Layer 1 (docx-mutation-certification-layer1).
//
// Covers spec.md Requirement "Certified transaction commits only after
// every gate passes": tasks 4.1 (success + gate failure), 4.2 (verify
// failure) and 4.3 (baseline changed before commit).
//
// The gate-failure and baseline-changed scenarios need to reach into the
// window between candidate-write and commit — a real, honest failure
// through the actual `Executor` + `Layer1Gate` pipeline, not a
// hand-assembled `Layer1Result`. `@testable import` reaches the two
// internal test hooks that open that window (`testHookAfterCandidateWritten`
// / `testHookBeforeBaselineRecheck`), mirroring the precedent in
// `OOXMLSwift.DocxWriter.write`'s `immediatelyBeforeGenerationCheck`.

import Darwin
import XCTest
@testable import DocxWorkflowLib

final class CertifiedTransactionTests: XCTestCase {

    // MARK: - Fixtures

    private func makeTempURL(prefix: String, ext: String = "docx") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString).\(ext)")
    }

    private func makeBaseline(texts: [String]) throws -> URL {
        var doc = WordDocument()
        for text in texts {
            doc.appendParagraph(Paragraph(text: text))
        }
        let url = makeTempURL(prefix: "ct-baseline")
        try DocxWriter.writeData(doc).write(to: url)
        return url
    }

    private func cleanup(_ urls: URL...) {
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }

    private func rejectedURL(for outputURL: URL) -> URL {
        let dir = outputURL.deletingLastPathComponent()
        let stem = outputURL.deletingPathExtension().lastPathComponent
        return dir.appendingPathComponent("\(stem).rejected.\(outputURL.pathExtension)")
    }

    // MARK: - 4.1 Success

    func testSuccessWritesOutputAndLeavesNoLeftovers() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        defer { cleanup(baseline, output) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        let certificate = try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output)

        XCTAssertEqual(certificate.status, .layer1Verified)
        XCTAssertTrue(certificate.layer1.passed)
        XCTAssertEqual(certificate.changedParts, ["word/document.xml"])
        XCTAssertNil(certificate.rejectedCandidateURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))

        // No candidate-<uuid> or rejected file remains beside the output.
        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path)
        let stem = output.deletingPathExtension().lastPathComponent
        let leftovers = dirEntries.filter { $0.hasPrefix(stem) && $0 != output.lastPathComponent }
        XCTAssertTrue(leftovers.isEmpty, "leftover files: \(leftovers)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: rejectedURL(for: output).path))
    }

    func testSuccessRemovesAPreExistingRejectedFile() throws {
        // "no candidate or rejected file remains in the directory" — even
        // one left over from an earlier failed run.
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let rejected = rejectedURL(for: output)
        try Data("stale rejected candidate".utf8).write(to: rejected)
        defer { cleanup(baseline, output, rejected) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )
        _ = try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output)

        XCTAssertFalse(FileManager.default.fileExists(atPath: rejected.path))
    }

    // MARK: - 4.1 Gate failure

    func testGateFailureLeavesPreExistingOutputUnchanged() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let originalOutputBytes = Data("this is the pre-existing output — must survive".utf8)
        try originalOutputBytes.write(to: output)
        defer { cleanup(baseline, output, rejectedURL(for: output)) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        // Simulates design.md's named risk: "The writer changes something
        // outside the allowed set in a case not yet seen" — corrupt
        // word/styles.xml directly in the freshly-written candidate.
        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: nil, warnHandler: { _ in },
                testHookAfterCandidateWritten: { candidateURL in
                    let dir = try ZipHelper.unzip(candidateURL)
                    defer { ZipHelper.cleanup(dir) }
                    let stylesURL = dir.appendingPathComponent("word/styles.xml")
                    let text = try String(contentsOf: stylesURL, encoding: .utf8)
                    try Data(text.replacingOccurrences(of: "</w:styles>", with: "<!-- ct-gate-failure --></w:styles>").utf8)
                        .write(to: stylesURL)
                    try ZipHelper.zip(dir, to: candidateURL)
                },
                testHookBeforeBaselineRecheck: nil
            )
        ) { error in
            guard let certError = error as? CertificationError, case .gateFailed(let certificate) = certError else {
                XCTFail("Expected .gateFailed, got \(error)")
                return
            }
            XCTAssertEqual(certificate.status, .rejected)
            XCTAssertFalse(certificate.layer1.passed)
            XCTAssertTrue(certificate.layer1.violations.contains { violation in
                if case .unexpectedChange(let part, _, _, _) = violation { return part == "word/styles.xml" }
                return false
            }, "\(certificate.layer1.violations)")
            XCTAssertNotNil(certificate.rejectedCandidateURL)
        }

        // The pre-existing output must be byte-identical to what it was.
        XCTAssertEqual(try Data(contentsOf: output), originalOutputBytes)

        // The rejected candidate carries the corruption.
        let rejected = rejectedURL(for: output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rejected.path))
        let rejectedDir = try ZipHelper.unzip(rejected)
        defer { ZipHelper.cleanup(rejectedDir) }
        let rejectedStyles = try String(contentsOf: rejectedDir.appendingPathComponent("word/styles.xml"), encoding: .utf8)
        XCTAssertTrue(rejectedStyles.contains("ct-gate-failure"))
    }

    // MARK: - 4.2 Verify failure

    func testVerifyFailureDoesNotCreateOutput() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        defer { cleanup(baseline, output, rejectedURL(for: output)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))],
            verify: VerifyAssertions(expectedParagraphsMin: 5)
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output)
        ) { error in
            guard let certError = error as? CertificationError, case .verifyFailed(let verifyError, let certificate) = certError else {
                XCTFail("Expected .verifyFailed, got \(error)")
                return
            }
            guard case .paragraphCountBelowMin(let expected, let observed) = verifyError else {
                XCTFail("Expected .paragraphCountBelowMin, got \(verifyError)")
                return
            }
            XCTAssertEqual(expected, 5)
            XCTAssertEqual(observed, 2)   // "intro" + the inserted paragraph
            XCTAssertEqual(certificate.status, .rejected)
            XCTAssertTrue(certificate.layer1.passed, "Layer 1 itself should still pass")
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - 4.3 Baseline changed before commit

    func testBaselineChangedBeforeCommitThrowsAndLeavesOutputUntouched() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        defer { cleanup(baseline, output, rejectedURL(for: output)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: nil, warnHandler: { _ in },
                testHookAfterCandidateWritten: nil,
                testHookBeforeBaselineRecheck: {
                    // Rewrite the baseline's bytes in place, after the gate
                    // already ran against the original bytes.
                    try Data("baseline changed underneath the transaction".utf8).write(to: baseline)
                }
            )
        ) { error in
            guard let certError = error as? CertificationError, case .baselineChanged(let certificate) = certError else {
                XCTFail("Expected .baselineChanged, got \(error)")
                return
            }
            XCTAssertEqual(certificate.status, .rejected)
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - Intent unavailable (no candidate exists)

    func testIntentUnavailableCreatesNoCandidateOrOutput() throws {
        // `MutationIntent.derive(from:)` cannot actually throw
        // `.intentUnavailable` through the real 12-case `Step` enum today
        // (every case it treats as runtime-functional already has a table
        // row — see MutationIntentTests). The `deriveIntent` seam injects a
        // failing derivation so this test can check the surrounding
        // contract for real: when intent derivation fails, `Executor` is
        // never invoked, so no candidate file is ever created, and the
        // output path — which did not exist beforehand — stays absent.
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        defer { cleanup(baseline, output, rejectedURL(for: output)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: nil, warnHandler: { _ in },
                testHookAfterCandidateWritten: nil, testHookBeforeBaselineRecheck: nil,
                deriveIntent: { _ in throw CertificationError.intentUnavailable(stepType: "insert_table") }
            )
        ) { error in
            guard let certError = error as? CertificationError, case .intentUnavailable(let stepType) = certError else {
                XCTFail("Expected .intentUnavailable, got \(error)")
                return
            }
            XCTAssertEqual(stepType, "insert_table")
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        // No stray candidate-<uuid>.docx either.
        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path)
        let stem = output.deletingPathExtension().lastPathComponent
        XCTAssertTrue(dirEntries.filter { $0.hasPrefix(stem) }.isEmpty)
    }

    // MARK: - R2 CRITICAL: certificate destination pre-flight (review Finding 1)
    //
    // A certificate destination whose parent directory does not exist must
    // fail BEFORE any file is written — regardless of whether the
    // underlying transaction would otherwise have succeeded or failed. This
    // is what turns the review's CLI reproduction ("--certificate
    // /nonexistent-dir/cert.json on an otherwise-successful apply exits 1
    // with an English Cocoa error") into a clean, documented, Traditional
    // Chinese failure instead of a corrupted success signal.

    func testCertificateDestinationInvalidPreventsAnyWriteEvenWhenTransactionWouldSucceed() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let certificateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ct-nonexistent-dir-\(UUID().uuidString)")
            .appendingPathComponent("cert.json")
        defer { cleanup(baseline, output) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: certificateURL
            )
        ) { error in
            guard let certError = error as? CertificationError,
                  case .certificateDestinationInvalid(let path, let reason) = certError else {
                XCTFail("Expected .certificateDestinationInvalid, got \(error)")
                return
            }
            XCTAssertEqual(path, certificateURL.path)
            XCTAssertFalse(reason.isEmpty)
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: certificateURL.path))
        // Nothing was written at all — no stray candidate file either.
        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path)
        let stem = output.deletingPathExtension().lastPathComponent
        XCTAssertTrue(dirEntries.filter { $0.hasPrefix(stem) }.isEmpty)
    }

    func testCertificateDestinationInvalidWinsOverAnUnderlyingVerifyFailure() throws {
        // Pre-flight runs before the transaction is even attempted, so the
        // reported reason is the certificate problem, never the verify
        // failure that would otherwise have occurred.
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let certificateURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ct-nonexistent-dir-\(UUID().uuidString)")
            .appendingPathComponent("cert.json")
        defer { cleanup(baseline, output) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))],
            verify: VerifyAssertions(expectedParagraphsMin: 99999)
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: certificateURL
            )
        ) { error in
            guard let certError = error as? CertificationError, case .certificateDestinationInvalid = certError else {
                XCTFail("Expected .certificateDestinationInvalid (pre-flight must win), got \(error)")
                return
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - R2 MEDIUM: output-path-is-directory pre-flight (review Finding 2)

    func testOutputPathIsExistingDirectoryFailsBeforeAnyWriteAndSurvivesIntact() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let outputDir = makeTempURL(prefix: "ct-outdir")
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let importantFile = outputDir.appendingPathComponent("important-file.txt")
        try Data("important data".utf8).write(to: importantFile)
        defer {
            try? FileManager.default.removeItem(at: baseline)
            try? FileManager.default.removeItem(at: outputDir)
        }

        let manifest = Manifest(
            baseline: baseline.path, output: outputDir.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: outputDir)
        ) { error in
            guard let certError = error as? CertificationError, case .outputPathIsDirectory(let path) = certError else {
                XCTFail("Expected .outputPathIsDirectory, got \(error)")
                return
            }
            XCTAssertEqual(path, outputDir.path)
        }

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputDir.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue, "the output path must still be a directory")
        XCTAssertEqual(try String(contentsOf: importantFile, encoding: .utf8), "important data")
    }

    // MARK: - R2 CRITICAL: certificate-write race after pre-flight validation passed
    //
    // The destination passed pre-flight, but the write itself still fails
    // (another process removed the directory, permissions changed, disk
    // full, ...). This must NOT change the transaction's own result — only
    // surface as a separate warning via `certificateWarnHandler`.

    func testCertificateWriteRaceAfterSuccessDoesNotOverwriteTransactionResult() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let certificateDir = FileManager.default.temporaryDirectory.appendingPathComponent("ct-cert-race-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: certificateDir, withIntermediateDirectories: true)
        let certificateURL = certificateDir.appendingPathComponent("cert.json")
        defer {
            cleanup(baseline, output)
            try? FileManager.default.removeItem(at: certificateDir)
        }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        var certificateWarning: String?
        let certificate = try CertifiedTransaction().apply(
            manifest: manifest, baselineURL: baseline, outputURL: output,
            certificateURL: certificateURL, warnHandler: { _ in },
            certificateWarnHandler: { msg in certificateWarning = msg },
            testHookAfterCandidateWritten: nil, testHookBeforeBaselineRecheck: nil,
            testHookAfterCommitBeforeCertificateWrite: {
                // Simulate the race: the destination passed pre-flight
                // validation, but something removed it before the write.
                try FileManager.default.removeItem(at: certificateDir)
            }
        )

        // The transaction's own result is unaffected by the certificate
        // write failing.
        XCTAssertEqual(certificate.status, .layer1Verified)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertNotNil(certificateWarning, "expected a certificate-write warning")
        XCTAssertFalse(FileManager.default.fileExists(atPath: certificateURL.path))
    }

    func testCertificateWriteRaceAfterRejectionKeepsOriginalFailureReason() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let certificateDir = FileManager.default.temporaryDirectory.appendingPathComponent("ct-cert-race-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: certificateDir, withIntermediateDirectories: true)
        let certificateURL = certificateDir.appendingPathComponent("cert.json")
        defer {
            cleanup(baseline, output, rejectedURL(for: output))
            try? FileManager.default.removeItem(at: certificateDir)
        }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))],
            verify: VerifyAssertions(expectedParagraphsMin: 5)
        )

        var certificateWarning: String?
        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: certificateURL, warnHandler: { _ in },
                certificateWarnHandler: { msg in certificateWarning = msg },
                testHookAfterCandidateWritten: nil, testHookBeforeBaselineRecheck: nil,
                testHookAfterCommitBeforeCertificateWrite: {
                    try FileManager.default.removeItem(at: certificateDir)
                }
            )
        ) { error in
            guard let certError = error as? CertificationError, case .verifyFailed(let verifyError, let certificate) = certError else {
                XCTFail("Expected .verifyFailed to survive the certificate-write race, got \(error)")
                return
            }
            guard case .paragraphCountBelowMin(let expected, let observed) = verifyError else {
                XCTFail("Expected .paragraphCountBelowMin, got \(verifyError)")
                return
            }
            XCTAssertEqual(expected, 5)
            XCTAssertEqual(observed, 2)
            XCTAssertNotNil(certificate.rejectedCandidateURL)
        }
        XCTAssertNotNil(certificateWarning, "expected a certificate-write warning")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - R3 CRITICAL (Finding A): certificate destination must not
    // collide with another path this transaction uses
    //
    // R2's `validateCertificateDestination` checked only that the
    // certificate destination was writable on its own — never that it was
    // a DIFFERENT file from the output, the baseline, or the
    // rejected-candidate path. Because the certificate write happens AFTER
    // the commit, a colliding path let the certificate JSON silently
    // overwrite the just-verified output (or the caller's own baseline),
    // while `apply` still returned success. These tests cover the three
    // paths `CertifiedTransaction` itself knows about; the fourth
    // (the manifest's own file path) is checked by the CLI layer, which is
    // the only layer that has that path at all — see
    // `MacDocDocxIntegrationTests`.

    func testCertificateDestinationConflictingWithOutputThrowsBeforeAnyWrite() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let originalBaselineBytes = try Data(contentsOf: baseline)
        defer { cleanup(baseline, output) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: output)
        ) { error in
            guard let certError = error as? CertificationError,
                  case .certificateDestinationConflictsWithOtherPath(let certificatePath, let role, let conflictingPath) = certError else {
                XCTFail("Expected .certificateDestinationConflictsWithOtherPath, got \(error)")
                return
            }
            XCTAssertEqual(certificatePath, output.path)
            XCTAssertEqual(conflictingPath, output.path)
            XCTAssertTrue(role.contains("輸出"), role)
        }

        // Nothing was written at all — the output the review's repro
        // showed silently overwritten with certificate JSON must simply
        // not exist, and the baseline must be untouched.
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try Data(contentsOf: baseline), originalBaselineBytes)
        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path)
        let stem = output.deletingPathExtension().lastPathComponent
        XCTAssertTrue(dirEntries.filter { $0.hasPrefix(stem) }.isEmpty)
    }

    func testCertificateDestinationConflictingWithBaselinePreservesBaselineBytes() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let originalBaselineBytes = try Data(contentsOf: baseline)
        defer { cleanup(baseline, output) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: baseline)
        ) { error in
            guard let certError = error as? CertificationError,
                  case .certificateDestinationConflictsWithOtherPath(_, let role, _) = certError else {
                XCTFail("Expected .certificateDestinationConflictsWithOtherPath, got \(error)")
                return
            }
            XCTAssertTrue(role.contains("baseline"), role)
        }

        // The user's own source file must survive byte-for-byte — this is
        // the review's second repro variant (source file silently
        // destroyed, no warning).
        XCTAssertEqual(try Data(contentsOf: baseline), originalBaselineBytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCertificateDestinationConflictingWithRejectedCandidatePathThrows() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let rejected = rejectedURL(for: output)
        defer { cleanup(baseline, output, rejected) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: rejected)
        ) { error in
            guard let certError = error as? CertificationError,
                  case .certificateDestinationConflictsWithOtherPath(_, let role, _) = certError else {
                XCTFail("Expected .certificateDestinationConflictsWithOtherPath, got \(error)")
                return
            }
            XCTAssertTrue(role.contains("rejected"), role)
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rejected.path))
    }

    /// The string-normalization tier (`resolvingSymlinksInPath` +
    /// `standardizedFileURL`) cannot catch two DIFFERENT path strings
    /// that happen to name the same inode — a hard link is the
    /// deterministic, filesystem-case-sensitivity-independent way to prove
    /// the device+inode fallback tier actually runs (as opposed to the
    /// string tier alone, which the two tests above already exercise).
    func testCertificateDestinationConflictingWithBaselineViaHardLinkIsDetected() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let hardLinkToBaseline = makeTempURL(prefix: "ct-baseline-hardlink")
        try FileManager.default.linkItem(at: baseline, to: hardLinkToBaseline)
        let originalBaselineBytes = try Data(contentsOf: baseline)
        defer { cleanup(baseline, output, hardLinkToBaseline) }

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: hardLinkToBaseline
            )
        ) { error in
            guard let certError = error as? CertificationError,
                  case .certificateDestinationConflictsWithOtherPath = certError else {
                XCTFail("Expected .certificateDestinationConflictsWithOtherPath, got \(error)")
                return
            }
        }

        XCTAssertEqual(try Data(contentsOf: baseline), originalBaselineBytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - R3 MEDIUM (Finding B): output-is-directory TOCTOU between
    // pre-flight and commit is closed by rename(2)'s own EISDIR refusal
    //
    // Reproduces the review's own probe: inject a directory at `outputURL`
    // in the window AFTER pre-flight validation ran (which saw no
    // directory there) but BEFORE the final commit. `FileManager
    // .replaceItemAt` silently deleted such a directory; POSIX `rename(2)`
    // refuses it with `EISDIR`, and the candidate — which passed every
    // gate — is preserved at the rejected-candidate path instead of lost.

    func testDirectoryAppearingBetweenPreFlightAndCommitDoesNotGetDeleted() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let rejected = rejectedURL(for: output)
        let importantFile = output.appendingPathComponent("important-file.txt")
        defer {
            cleanup(baseline, rejected)
            try? FileManager.default.removeItem(at: output)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: nil, warnHandler: { _ in },
                testHookAfterCandidateWritten: nil,
                testHookBeforeBaselineRecheck: {
                    // Pre-flight already ran (step 0) and saw no directory
                    // here. This is the window between it and the commit.
                    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                    try Data("important data".utf8).write(to: importantFile)
                }
            )
        ) { error in
            guard let certError = error as? CertificationError, case .commitFailed(let path, let reason, let rejectedCandidatePath) = certError else {
                XCTFail("Expected .commitFailed, got \(error)")
                return
            }
            XCTAssertEqual(path, output.path)
            XCTAssertFalse(reason.isEmpty)
            XCTAssertEqual(rejectedCandidatePath, rejected.path)
        }

        // The directory and its contents must survive — this is the
        // review's exact failure mode, now refused instead of silently
        // destroyed.
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue, "the output path must still be a directory")
        XCTAssertEqual(try String(contentsOf: importantFile, encoding: .utf8), "important data")

        // The candidate — which passed every gate — is preserved at the
        // rejected path, not lost.
        XCTAssertTrue(FileManager.default.fileExists(atPath: rejected.path))
        let rejectedDoc = try DocxReader.read(from: rejected, wireTreeBackedViews: false)
        var foundInserted = false
        for child in rejectedDoc.body.children {
            if case .paragraph(let p) = child, p.text.contains("inserted") { foundInserted = true }
        }
        XCTAssertTrue(foundInserted, "the rejected candidate should carry the applied change")
    }

    // MARK: - R3b: post-commit re-check catches a same-file collision that
    // pre-flight cannot (review-c137-r2.md's follow-up on Finding A)
    //
    // `--output Out.docx --certificate out.docx`, NEITHER existing before
    // the call: pre-flight's `filesAreIdentical` cannot fold the case
    // difference in a leaf component that has not been created yet (there
    // is nothing on disk to ask "what case do you actually have"), and its
    // device/inode tier needs at least one file to exist. Once the commit
    // creates `Out.docx`, a case-insensitive filesystem's directory lookup
    // means `out.docx` names the SAME entry — so the certificate write,
    // unchecked, would silently overwrite the just-committed output.

    /// True when `directory`'s filesystem folds case for lookups (APFS's
    /// default). Probes empirically — creates a file under a name with a
    /// guaranteed-different-case counterpart and checks whether the
    /// lowercased spelling resolves to it — rather than querying volume
    /// attributes, per the coordinator's explicit instruction that this
    /// follow-up should not need to.
    private func directoryIsCaseInsensitive(_ directory: URL) -> Bool {
        let name = "CASEPROBE-\(UUID().uuidString)"
        let mixedCase = directory.appendingPathComponent(name)
        let lowered = directory.appendingPathComponent(name.lowercased())
        FileManager.default.createFile(atPath: mixedCase.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: mixedCase) }
        return FileManager.default.fileExists(atPath: lowered.path)
    }

    func testCertificateDestinationCollidingWithOutputOnlyByCaseIsCaughtAfterCommit() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ct-case-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        guard directoryIsCaseInsensitive(tempDir) else {
            throw XCTSkip("this filesystem is case-sensitive — the R3b collision needs a case-insensitive volume (APFS's default)")
        }

        let baseline = try makeBaseline(texts: ["intro"])
        let outputURL = tempDir.appendingPathComponent("Out.docx")
        let certificateURL = tempDir.appendingPathComponent("out.docx")   // same file once created, different case
        defer { try? FileManager.default.removeItem(at: baseline) }

        XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path), "the point of this test is that neither path exists before the call")
        XCTAssertFalse(FileManager.default.fileExists(atPath: certificateURL.path))

        let manifest = Manifest(
            baseline: baseline.path, output: outputURL.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        var certificateWarning: String?
        let certificate = try CertifiedTransaction().apply(
            manifest: manifest, baselineURL: baseline, outputURL: outputURL,
            certificateURL: certificateURL, warnHandler: { _ in },
            certificateWarnHandler: { msg in certificateWarning = msg }
        )

        // The transaction itself succeeded — that result is reported as-is.
        XCTAssertEqual(certificate.status, .layer1Verified)
        XCTAssertNotNil(certificateWarning, "expected a certificate-write warning naming the post-commit collision")
        XCTAssertTrue(certificateWarning?.contains("憑證寫入已取消") == true)
        XCTAssertFalse(certificateWarning?.hasSuffix("。") == true, "the caller ends the sentence (macdoc#137)")

        // The output must still be the committed, valid .docx — not
        // overwritten by certificate JSON that a case-insensitive
        // collision would otherwise have routed to the exact same
        // directory entry.
        let doc = try DocxReader.read(from: outputURL, wireTreeBackedViews: false)
        var foundInserted = false
        for child in doc.body.children {
            if case .paragraph(let p) = child, p.text.contains("inserted") { foundInserted = true }
        }
        XCTAssertTrue(foundInserted, "output must still be the committed .docx, not certificate JSON")
    }

    // MARK: - R4 review Finding E: `--output` is itself a symbolic link.
    //
    // POSIX `rename(2)` (used by `commit` since the R3 review's Finding B
    // fix) replaces a symlink's own directory entry, not the file it
    // points to — before that switch, `FileManager.replaceItemAt` threw
    // for this same case and touched neither. Rejecting it here keeps that
    // same "safe failure" shape instead of silently severing an alias
    // relationship the caller had set up.

    func testOutputPathThatIsAlreadyASymlinkIsRejectedBeforeAnyWrite() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let realTarget = makeTempURL(prefix: "ct-symlink-target")
        try Data("original target content".utf8).write(to: realTarget)
        let outputLink = makeTempURL(prefix: "ct-out-symlink")
        try FileManager.default.createSymbolicLink(at: outputLink, withDestinationURL: realTarget)
        defer {
            cleanup(baseline, realTarget)
            try? FileManager.default.removeItem(at: outputLink)
        }

        let manifest = Manifest(
            baseline: baseline.path, output: outputLink.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: outputLink,
                certificateURL: nil, warnHandler: { _ in }
            )
        ) { error in
            guard let certError = error as? CertificationError,
                  case .outputPathIsSymlink(let path, let target, let rejectedCandidatePath) = certError else {
                XCTFail("Expected .outputPathIsSymlink, got \(error)")
                return
            }
            XCTAssertEqual(path, outputLink.path)
            XCTAssertTrue(target.contains(realTarget.lastPathComponent), target)
            XCTAssertNil(rejectedCandidatePath, "no candidate exists yet at pre-flight time")
        }

        // The symlink itself must still be a symlink, and its target must
        // be byte-for-byte unchanged.
        let resolvedDestination = try FileManager.default.destinationOfSymbolicLink(atPath: outputLink.path)
        XCTAssertEqual(resolvedDestination, realTarget.path)
        XCTAssertEqual(try String(contentsOf: realTarget, encoding: .utf8), "original target content")
    }

    func testOutputPathBecomingASymlinkBetweenPreFlightAndCommitIsRejectedAndCandidatePreserved() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out")
        let rejected = rejectedURL(for: output)
        let realTarget = makeTempURL(prefix: "ct-symlink-target")
        try Data("original target content".utf8).write(to: realTarget)
        defer {
            cleanup(baseline, rejected, realTarget)
            try? FileManager.default.removeItem(at: output)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output,
                certificateURL: nil, warnHandler: { _ in },
                testHookAfterCandidateWritten: nil,
                testHookBeforeBaselineRecheck: {
                    // Pre-flight already ran (step 0) and saw nothing here.
                    // This is the window between it and the commit.
                    try FileManager.default.createSymbolicLink(at: output, withDestinationURL: realTarget)
                }
            )
        ) { error in
            guard let certError = error as? CertificationError,
                  case .outputPathIsSymlink(let path, _, let rejectedCandidatePath) = certError else {
                XCTFail("Expected .outputPathIsSymlink, got \(error)")
                return
            }
            XCTAssertEqual(path, output.path)
            XCTAssertEqual(rejectedCandidatePath, rejected.path)
        }

        let resolvedDestination = try FileManager.default.destinationOfSymbolicLink(atPath: output.path)
        XCTAssertEqual(resolvedDestination, realTarget.path)
        XCTAssertEqual(try String(contentsOf: realTarget, encoding: .utf8), "original target content")

        XCTAssertTrue(FileManager.default.fileExists(atPath: rejected.path))
        let rejectedDoc = try DocxReader.read(from: rejected, wireTreeBackedViews: false)
        var foundInserted = false
        for child in rejectedDoc.body.children {
            if case .paragraph(let p) = child, p.text.contains("inserted") { foundInserted = true }
        }
        XCTAssertTrue(foundInserted, "the rejected candidate should carry the applied change")
    }

    // MARK: - R4 review Finding F: overwriting an existing output loses
    // its permissions/ACL/xattrs/creation date under plain `rename(2)`.

    func testOverwritingExistingOutputPreservesPermissionsXattrsAndCreationDateButNotModificationTime() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = try makeBaseline(texts: ["old content"])
        defer { cleanup(baseline, output) }

        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: output.path)
        let oldCreationDate = Date(timeIntervalSince1970: 1_000_000_000)
        let oldModificationDate = Date(timeIntervalSince1970: 1_100_000_000)
        try fm.setAttributes([.creationDate: oldCreationDate, .modificationDate: oldModificationDate], ofItemAtPath: output.path)
        let xattrName = "com.example.macdoc137.marker"
        let xattrValue = "r4-finding-f"
        let xattrResult = xattrValue.withCString { value in
            setxattr(output.path, xattrName, value, strlen(value), 0, 0)
        }
        XCTAssertEqual(xattrResult, 0, "test setup: setxattr itself must succeed")

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        let certificate = try CertifiedTransaction().apply(
            manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: nil, warnHandler: { _ in }
        )
        XCTAssertEqual(certificate.status, .layer1Verified)

        let newAttributes = try fm.attributesOfItem(atPath: output.path)
        XCTAssertEqual((newAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o640, "permissions must survive the overwrite")
        XCTAssertEqual(newAttributes[.creationDate] as? Date, oldCreationDate, "creation date must survive the overwrite")
        XCTAssertNotEqual(
            newAttributes[.modificationDate] as? Date, oldModificationDate,
            "modification time must NOT be copied from the old file — the content genuinely changed"
        )

        var buffer = [UInt8](repeating: 0, count: 64)
        let length = getxattr(output.path, xattrName, &buffer, buffer.count, 0, 0)
        XCTAssertGreaterThan(length, 0, "custom extended attribute must survive the overwrite")
        XCTAssertEqual(String(bytes: buffer.prefix(max(length, 0)), encoding: .utf8), xattrValue)

        let doc = try DocxReader.read(from: output, wireTreeBackedViews: false)
        var foundInserted = false
        for child in doc.body.children {
            if case .paragraph(let p) = child, p.text.contains("inserted") { foundInserted = true }
        }
        XCTAssertTrue(foundInserted)
    }

    func testMetadataPreservationFailureRejectsCommitAndLeavesOldOutputUnchanged() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = try makeBaseline(texts: ["old content"])
        let rejected = rejectedURL(for: output)
        let originalOutputBytes = try Data(contentsOf: output)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: output.path)
            cleanup(baseline, output, rejected)
        }

        // Deterministic, non-racy reproduction of "copyfile(3) itself
        // fails": mode 0 still lets `stat` (used by `fileExists` and
        // `attributesOfItem`) see the file — `stat` only needs search
        // permission on the parent directories, not read permission on
        // the file itself — but it blocks `copyfile`'s own `open()` of it.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: output.path)

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )

        XCTAssertThrowsError(
            try CertifiedTransaction().apply(
                manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: nil, warnHandler: { _ in }
            )
        ) { error in
            guard let certError = error as? CertificationError,
                  case .metadataPreservationFailed(let path, let reason, let rejectedCandidatePath) = certError else {
                XCTFail("Expected .metadataPreservationFailed, got \(error)")
                return
            }
            XCTAssertEqual(path, output.path)
            XCTAssertFalse(reason.isEmpty)
            XCTAssertEqual(rejectedCandidatePath, rejected.path)
        }

        // The commit never happened: restore read access (mode 0 blocks
        // even the owner) and confirm the old output's bytes are exactly
        // what they were before this call.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: output.path)
        XCTAssertEqual(try Data(contentsOf: output), originalOutputBytes)

        XCTAssertTrue(FileManager.default.fileExists(atPath: rejected.path))
        let rejectedDoc = try DocxReader.read(from: rejected, wireTreeBackedViews: false)
        var foundInserted = false
        for child in rejectedDoc.body.children {
            if case .paragraph(let p) = child, p.text.contains("inserted") { foundInserted = true }
        }
        XCTAssertTrue(foundInserted)
    }

    func testNewOutputWithNoPriorFileIsUnaffectedByMetadataPreservation() throws {
        let baseline = try makeBaseline(texts: ["intro"])
        let output = makeTempURL(prefix: "ct-out-fresh")
        defer { cleanup(baseline, output) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path), "the point of this test is that output does not pre-exist")

        let manifest = Manifest(
            baseline: baseline.path, output: output.path,
            steps: [.insertParagraph(InsertParagraphStep(anchor: .afterText("intro"), content: "inserted"))]
        )
        let certificate = try CertifiedTransaction().apply(
            manifest: manifest, baselineURL: baseline, outputURL: output, certificateURL: nil, warnHandler: { _ in }
        )
        XCTAssertEqual(certificate.status, .layer1Verified)

        // `preserveMetadataIfOverwriting` is a no-op whenever `outputURL`
        // did not already exist — a brand-new output keeps whatever
        // `Executor`/`DocxWriter` gave it, exactly as before this fix
        // existed. Checked as a basic sanity bound (owner read/write bits
        // set) rather than one exact mode value, since the precise default
        // depends on the running process's umask.
        let permissions = (try FileManager.default.attributesOfItem(atPath: output.path)[.posixPermissions] as? NSNumber)?.uint16Value ?? 0
        XCTAssertEqual(permissions & 0o600, 0o600, "the owner must still be able to read and write a freshly created output")
    }
}
