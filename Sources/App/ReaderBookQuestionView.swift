import SwiftUI
import AppKit

struct ReaderBookQuestionView: View {
    @ObservedObject var model: ReaderBookQuestionModel
    let document: ReaderBookDocument
    let selectionTitle: String
    var onSource: ((Int) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask about the extracted text").font(.system(size: 14, weight: .semibold))
            TextField("For example: Why does the search range shrink?", text: Binding(get: { model.question }, set: { model.updateQuestion($0) }), axis: .vertical)
                .lineLimit(2...4).textFieldStyle(.roundedBorder).font(.system(size: 14))
                .accessibilityLabel("Question about this book").disabled(model.isBusy)
            Text("\(model.question.utf8.count) / 2,000 UTF-8 bytes · each question stands alone").font(.system(size: 11))
            if let plan = model.plan {
                Text("\(selectionTitle): up to \(plan.estimatedRequests) AI request\(plan.estimatedRequests == 1 ? "" : "s")").font(.system(size: 12))
            } else if model.question.isEmpty {
                Text("Enter a question to see the request estimate. AI starts only when you choose Ask.").font(.system(size: 12))
            }
            if selectionTitle != "Whole book", let plan = model.bookPlan {
                Text("Ask book: up to \(plan.estimatedRequests) AI requests across all extracted text.").font(.system(size: 11))
            } else if selectionTitle != "Whole book", let error = model.bookPreflightError {
                Text("Ask book: " + error + " Choose a narrower chapter or page range.").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            if model.isBusy {
                HStack {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.progress?.stage ?? "Preparing question…").font(.system(size: 13))
                        if let progress = model.progress { Text("\(progress.completedRequests) of up to \(progress.estimatedRequests) steps").font(.system(size: 12)) }
                    }
                    Spacer()
                    Button("Cancel") { model.cancel() }
                }.padding(10).background(Color(red: 0.86, green: 0.89, blue: 0.80), in: RoundedRectangle(cornerRadius: 6))
            }
            if let error = model.error {
                Text(error).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            }
            if let result = model.result {
                if let answer = result.answer {
                    Text(answer.status == .supported ? "Supported answer · extracted text only" : "Insufficient evidence · extracted text only").font(.system(size: 13, weight: .semibold))
                    Text(answer.answer).font(.system(size: 17, design: .serif)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    coverage(result)
                    if result.chunks.count > 1 { Text("Synthesized from question-specific evidence across extracted sections.").font(.system(size: 11)).fixedSize(horizontal: false, vertical: true) }
                    points(answer)
                } else {
                    Text("Incomplete evidence · no final answer").font(.system(size: 13, weight: .semibold))
                    coverage(result)
                    Text("Completed evidence is retained below. Choose Retry question to check the remaining text before producing an answer.").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    ForEach(result.chunks, id: \.chunk.id) { chunk in
                        DisclosureGroup("Evidence · " + location(chunk.chunk.sourceIDs)) { note(chunk.note).padding(.top, 6) }
                    }
                }
            } else if !model.isBusy && model.error == nil {
                Text("Answers cite original passages. Missing pages, images and diagrams cannot supply evidence.").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            Text("Q&A stays in this session. Copy an answer to keep it; Save in Summary saves only the summary.").font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func location(_ ids: [Int]) -> String {
        let locators = ids.compactMap { id in document.sources.first(where: { $0.id == id }).map { document.units[$0.unitID - 1].locator } }
        return Array(Set(locators)).sorted().joined(separator: "; ")
    }
    @ViewBuilder private func coverage(_ result: ReaderBookQuestionResult) -> some View {
        let units = Set(result.unitIDs)
        let total = document.sources.filter { units.contains($0.unitID) }.count
        let processed = result.chunks.flatMap { $0.chunk.sourceIDs }.count
        let missing = document.unreadableUnitIDs.filter { units.contains($0) }.count
        Text("Coverage: \(processed) of \(total) extracted passages checked · \(total - processed) unprocessed · \(missing) location(s) missing readable text.")
            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private func note(_ answer: ReaderBookAnswer) -> some View {
        Text(answer.status == .supported ? "Supported by extracted text" : "Insufficient evidence in extracted text").font(.system(size: 12, weight: .semibold))
        Text(answer.answer).font(.system(size: 17, design: .serif)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        points(answer)
    }
    @ViewBuilder private func points(_ answer: ReaderBookAnswer) -> some View {
        ForEach(Array(answer.points.enumerated()), id: \.offset) { _, point in
            VStack(alignment: .leading, spacing: 6) {
                Text(point.text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if onSource != nil { ReaderSourceLinks(ids: point.sourceIDs, onSource: onSource) }
                ForEach(point.sourceIDs, id: \.self) { id in
                    if let source = document.sources.first(where: { $0.id == id }) {
                        DisclosureGroup("[\(id)] " + document.units[source.unitID - 1].locator) {
                            Text(source.text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                        }.font(.system(size: 12))
                    }
                }
            }
        }
    }
}

struct ReaderBookQuestionActions: View {
    @ObservedObject var model: ReaderBookQuestionModel
    var externalBusy: Bool
    var onAskSelection: () -> Void
    var onAskBook: () -> Void
    var body: some View {
        HStack {
            if model.result != nil {
                Button(model.result?.isComplete == false ? "Copy evidence" : "Copy answer") {
                    guard let text = model.copyText() else { return }
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                }
            }
            Spacer()
            Button(model.error != nil || model.result?.isComplete == false ? "Retry question" : "Ask selection", action: onAskSelection)
                .disabled(model.isBusy || externalBusy || model.plan == nil)
            Button("Ask book", action: onAskBook).disabled(model.isBusy || externalBusy || model.bookPlan == nil)
        }.controlSize(.small)
    }
}
