import XCTest
@testable import ToeicKit

final class ReadingTests: XCTestCase {
    private func question(_ id: String, _ skill: ReadingSkill, blank: Int? = nil, evidence: [ReadingRef] = []) -> ReadingQuestion {
        ReadingQuestion(id: id, skill: skill, blank: blank, stem: blank == nil ? "What?" : nil, stemKo: blank == nil ? "무엇?" : nil,
                        choices: ["a", "b", "c", "d"], choicesKo: ["가", "나", "다", "라"], answer: 1, evidence: evidence)
    }

    private func passage(_ kind: PassageKind = .email, _ sentences: [String] = ["One.", "Two."]) -> ReadingPassage {
        ReadingPassage(kind: kind, blocks: [ReadingBlock(style: .paragraph, units: sentences.map { ReadingUnit(text: $0, ko: "해석") })])
    }

    /// Part 7 세트: 지문 수와 문제 유형을 정해서 만든다.
    private func set7(_ id: String, passages: Int = 1, skills: [ReadingSkill] = [.detail, .inference]) -> ReadingSet {
        ReadingSet(id: id, part: .part7, passages: (0..<passages).map { _ in passage() },
                   questions: skills.enumerated().map { question("\(id)-q\($0.offset + 1)", $0.element) })
    }

    private func set6(_ id: String) -> ReadingSet {
        ReadingSet(id: id, part: .part6, passages: [passage(.notice, ["We will [[1]] the hours.", "[[2]]", "Please [[3]] us.", "It is [[4]]."])],
                   questions: [question("\(id)-q1", .vocab, blank: 1), question("\(id)-q2", .sentence, blank: 2),
                               question("\(id)-q3", .form, blank: 3), question("\(id)-q4", .tense, blank: 4)])
    }

    private let day0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: 문제 파일

    private func appBank() throws -> ReadingBank {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent() // Tests
            .deletingLastPathComponent().deletingLastPathComponent() // 프로젝트
        let data = try Data(contentsOf: root.appendingPathComponent("App/Resources/ReadingSets.json"))
        let bank = try ReadingBank.decode(data)
        let raw = try JSONDecoder().decode([ReadingSet].self, from: data)
        XCTAssertEqual(bank.sets.map(\.id), raw.map(\.id), "앱에서 제외되는 세트가 없어야 한다")
        return bank
    }

    func testAppReadingQuestionsAndEvidence() throws {
        let bank = try appBank()
        XCTAssertEqual(Set(bank.sets.map(\.id)).count, bank.sets.count)
        let questions = bank.sets.flatMap(\.questions)
        XCTAssertEqual(Set(questions.map(\.id)).count, questions.count)
        for question in questions {
            XCTAssertNotNil(question.skill, question.id)
            XCTAssertFalse(question.explanation.isEmpty, question.id)
            if question.skill == .crossRef {
                XCTAssertGreaterThanOrEqual(Set(question.evidence.map(\.p)).count, 2, question.id)
            }
        }
        XCTAssertGreaterThanOrEqual(questions.filter { $0.skill == .insertion }.count, ReadingAnalysis.minimumAttempts)
        // 인터넷 불만을 밝힌 두 문장과 취소 시점을 비교할 때 필요한 두 날짜를 인정한다.
        let internet = try XCTUnwrap(bank.question("s06-05-q2")).question.evidence
        XCTAssertTrue(internet.contains(ReadingRef(p: 0, b: 4, u: 0)))
        XCTAssertTrue(internet.contains(ReadingRef(p: 0, b: 4, u: 1)))
        let multi = try XCTUnwrap(bank.question("m02-04-q5")).question.evidence
        XCTAssertTrue(multi.contains(ReadingRef(p: 2, b: 0, u: 2)))
        XCTAssertTrue(multi.contains(ReadingRef(p: 0, b: 3, u: 2)))
    }

    func testAdvancedPracticeFromAppBank() throws {
        let bank = try appBank()
        let filter = ReadingFilter(advancedOnly: true)
        for part in [ReadingPart.part6, .part7] {
            let sets = bank.sets(of: part)
            let advanced = sets.filter(\.isAdvanced)
            XCTAssertLessThan(advanced.count, sets.count)
            XCTAssertGreaterThanOrEqual(advanced.flatMap(\.questions).count, 32)
            XCTAssertTrue(sets.allSatisfy(ReadingFilter.all.matches))
            var asked = Set<String>()
            for expected in advanced {
                let next = ReadingPicker.nextPractice(in: bank, part: part, filter: filter, lastSeen: [:], skipping: asked)
                XCTAssertEqual(next?.id, expected.id)
                asked.insert(expected.id)
            }
            XCTAssertNil(ReadingPicker.nextPractice(in: bank, part: part, filter: filter, lastSeen: [:], skipping: asked))
        }
        let multiple = ReadingFilter(skills: [.crossRef], layout: .triple, advancedOnly: true)
        let next = try XCTUnwrap(ReadingPicker.nextPractice(in: bank, part: .part7, filter: multiple, lastSeen: [:]))
        XCTAssertTrue(next.isAdvanced)
        XCTAssertEqual(next.layout, .triple)
        XCTAssertTrue(next.questions.contains { $0.skill == .crossRef })
    }

    func testAppBankKeepsTestLengthWhenSomeSizesRunOut() throws {
        let bank = try appBank()
        for (plan, freshRounds) in [(ReadingTestPlan.part6, 12), (.part7Mini, 5), (.part7Full, 3)] {
            var seen: [String: Date] = [:]
            for round in 0..<(freshRounds + 2) {
                let sets = ReadingPicker.testSets(from: bank, plan: plan, lastSeen: seen)
                XCTAssertEqual(Set(sets.map(\.id)).count, plan.setCount)
                XCTAssertEqual(sets.flatMap(\.questions).count, plan.questionCount)
                XCTAssertEqual(sets.filter { $0.layout == .single }.map(\.questions.count), plan.singleQuestionCounts)
                for set in sets {
                    if round < freshRounds { XCTAssertNil(seen[set.id], set.id) }
                    seen[set.id] = day0.addingTimeInterval(Double(round))
                }
            }
        }
    }

    func testPart7FullAfterSinglePassagePractice() throws {
        let bank = try appBank()
        let filter = ReadingFilter(layout: .single)
        var seen: [String: Date] = [:]
        let singles = bank.sets(of: .part7).filter(filter.matches)
        for index in singles.indices {
            let set = try XCTUnwrap(ReadingPicker.nextPractice(in: bank, part: .part7, filter: filter, lastSeen: seen))
            seen[set.id] = day0.addingTimeInterval(Double(index))
            let full = ReadingPicker.testSets(from: bank, plan: .part7Full, lastSeen: seen)
            XCTAssertEqual(full.flatMap(\.questions).count, 54, "단일 지문 \(index + 1)세트 연습 후 실전")
        }
    }

    func testDecodeAppFormat() throws {
        let json = """
        [{"id":"s01-01","part":7,"passages":[{"kind":"email","blocks":[
            {"type":"fields","units":[{"cells":["To","All staff"]}]},
            {"type":"p","units":[{"text":"The lot will be closed.","ko":"주차장은 폐쇄됩니다."},{"text":"Park in the garage.","ko":"주차 건물에 주차하세요."}]},
            {"type":"chat","units":[{"text":"On it.","ko":"제가 할게요.","speaker":"Dana","time":"10:12 A.M."}]}]}],
          "questions":[{"id":"s01-01-q1","skill":"p7.detail","stem":"Where?","stemKo":"어디?","choices":["a","b","c","d"],
            "choicesKo":["가","나","다","라"],"answer":2,"explanation":"해설","evidence":[{"p":0,"b":1,"u":1}],
            "paraphrases":[{"from":"at no charge","to":"free","ko":"무료로"}]}]},
         {"id":"bad-01","part":7,"passages":[{"kind":"email","blocks":[]}],
          "questions":[{"id":"bad-01-q1","skill":"p7.detail","stem":"?","choices":["a","b"],"choicesKo":["가","나"],"answer":0}]}]
        """
        let bank = try ReadingBank.decode(Data(json.utf8))
        XCTAssertEqual(bank.sets.map(\.id), ["s01-01"], "보기가 4개가 아닌 세트는 뺀다")
        let set = try XCTUnwrap(bank.set("s01-01"))
        XCTAssertEqual(set.part, .part7)
        XCTAssertEqual(set.layout, .single)
        XCTAssertEqual(set.passages[0].kind, .email)
        XCTAssertEqual(set.passages[0].blocks.map(\.style), [.fields, .paragraph, .chat])
        XCTAssertEqual(set.passages[0].blocks[0].units[0].plainText, "To | All staff")
        let found = try XCTUnwrap(bank.question("s01-01-q1"))
        XCTAssertEqual(found.question.skill, .detail)
        XCTAssertEqual(set.unit(found.question.evidence[0])?.text, "Park in the garage.")
        XCTAssertEqual(found.question.paraphrases.first?.to, "free")
        XCTAssertEqual(bank.questionCount(of: .part7), 1)
        XCTAssertEqual(bank.questionCount(of: .part6), 0)
    }

    func testEvidenceOutOfRangeDropsSet() {
        let broken = ReadingSet(id: "x", part: .part7, passages: [passage()],
                                questions: [question("x-q1", .detail, evidence: [ReadingRef(p: 0, b: 0, u: 9)])])
        XCTAssertFalse(broken.isWellFormed)
        XCTAssertTrue(set7("ok").isWellFormed)
    }

    func testPart6NeedsBlankInPassage() {
        XCTAssertTrue(set6("a").isWellFormed)
        let missing = ReadingSet(id: "b", part: .part6, passages: [passage(.notice, ["No blanks here."])],
                                 questions: [question("b-q1", .vocab, blank: 1)])
        XCTAssertFalse(missing.isWellFormed)
    }

    func testBlankSegments() {
        XCTAssertEqual(ReadingText.segments(of: "will [[1]] its hours"), [.text("will "), .blank(1), .text(" its hours")])
        XCTAssertEqual(ReadingText.segments(of: "[[3]], the room"), [.blank(3), .text(", the room")])
        XCTAssertEqual(ReadingText.segments(of: "No blank."), [.text("No blank.")])
        XCTAssertEqual(ReadingText.segments(of: "Odd [[x]] mark"), [.text("Odd [[x]] mark")])
        XCTAssertEqual(ReadingText.blanks(in: "[[2]] and [[4]]"), [2, 4])
        XCTAssertTrue(ReadingText.isWholeBlank(" [[2]] "))
        XCTAssertFalse(ReadingText.isWholeBlank("[[2]], then"))
    }

    func testQuotedTextAndLocate() {
        func stem(_ text: String) -> ReadingQuestion {
            ReadingQuestion(id: "q", skill: .synonym, stem: text, stemKo: "뜻", choices: ["a", "b", "c", "d"], choicesKo: ["가", "나", "다", "라"], answer: 0)
        }
        XCTAssertEqual(stem("The word \"cover\" in paragraph 2 is closest in meaning to").quotedText, "cover")
        XCTAssertEqual(stem("What does she mean when she writes, \u{201C}That would do it\u{201D}?").quotedText, "That would do it")
        XCTAssertNil(stem("What is indicated about the garage?").quotedText)
        XCTAssertNil(question("x", .form, blank: 1).quotedText)

        let set = ReadingSet(id: "s", part: .part7, passages: [
            passage(.email, ["We will cover the cost.", "Please cover the table."]),
            passage(.chat, ["That would do it.", "OK."]),
        ], questions: [question("s-q1", .detail)])
        XCTAssertEqual(set.locate("cover"), ReadingRef(p: 0, b: 0, u: 0), "처음 나오는 곳")
        XCTAssertEqual(set.locate("cover", preferring: [ReadingRef(p: 0, b: 0, u: 1)]), ReadingRef(p: 0, b: 0, u: 1), "근거 문장을 먼저 본다")
        XCTAssertEqual(set.locate("that would do it"), ReadingRef(p: 1, b: 0, u: 0), "대소문자와 끝의 문장 부호는 무시")
        XCTAssertNil(set.locate("refund"))
    }

    func testSkillParts() {
        XCTAssertEqual(ReadingSkill.skills(of: .part6), [.form, .tense, .vocab, .connector, .sentence])
        XCTAssertEqual(ReadingSkill.skills(of: .part7).count, 8)
        XCTAssertEqual(ReadingSkill.crossRef.part, .part7)
    }

    // MARK: 고르기

    func testPracticeUnseenFirstThenOldest() {
        let bank = ReadingBank(sets: [set7("s1"), set6("a1"), set7("s2"), set7("s3")])
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, lastSeen: [:])?.id, "s1")
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part6, lastSeen: [:])?.id, "a1")
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, lastSeen: ["s1": day0])?.id, "s2")
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, lastSeen: [:], skipping: ["s1", "s2"])?.id, "s3")
        let seen = ["s1": day0.addingTimeInterval(50), "s2": day0, "s3": day0.addingTimeInterval(90)]
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, lastSeen: seen)?.id, "s2", "다 풀었으면 가장 오래전에 푼 세트")
        XCTAssertNil(ReadingPicker.nextPractice(in: bank, part: .part7, lastSeen: seen, skipping: ["s1", "s2", "s3"]))
    }

    func testPracticeFilters() {
        let bank = ReadingBank(sets: [
            set7("s1", skills: [.detail, .detail]),
            set7("s2", skills: [.inference, .detail]),
            set7("m1", passages: 2, skills: [.inference, .inference, .crossRef]),
            set7("s3", skills: [.inference, .inference]),
        ])
        let inference = ReadingFilter(skills: [.inference])
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, filter: inference, lastSeen: [:])?.id, "m1",
                       "그 유형 문제가 가장 많은 세트부터 (같으면 앞에 있는 세트)")
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, filter: inference, lastSeen: ["m1": day0, "s3": day0])?.id, "s2")
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, filter: ReadingFilter(layout: .double), lastSeen: [:])?.id, "m1")
        XCTAssertNil(ReadingPicker.nextPractice(in: bank, part: .part7, filter: ReadingFilter(layout: .triple), lastSeen: [:]))
        XCTAssertNil(ReadingPicker.nextPractice(in: bank, part: .part7, filter: ReadingFilter(skills: [.intent]), lastSeen: [:]))
        XCTAssertEqual(ReadingPicker.nextPractice(in: bank, part: .part7, filter: ReadingFilter(kind: .email), lastSeen: [:])?.id, "s1")
        XCTAssertNil(ReadingPicker.nextPractice(in: bank, part: .part7, filter: ReadingFilter(kind: .article), lastSeen: [:]))
    }

    func testTestPlanShape() {
        XCTAssertEqual(ReadingTestPlan.part6.questionCount, 16)
        XCTAssertEqual(ReadingTestPlan.part7Mini.questionCount, 24)
        XCTAssertEqual(ReadingTestPlan.part7Full.questionCount, 54)
        XCTAssertEqual(ReadingTestPlan.part7Full.setCount, 15)
        XCTAssertEqual(ReadingTestPlan.plans(for: .part7).map(\.id), ["p7mini", "p7full"])
        XCTAssertEqual(ReadingTestPlan.plan(id: "p6")?.timeLimit, 480)
    }

    func testTestSetsFollowPlanAndPreferUnseen() {
        var sets: [ReadingSet] = []
        // 단일: 2문제 3개, 3문제 3개, 4문제 2개
        for n in 1...3 { sets.append(set7("two\(n)", skills: [.detail, .purpose])) }
        for n in 1...3 { sets.append(set7("three\(n)", skills: [.detail, .purpose, .inference])) }
        for n in 1...2 { sets.append(set7("four\(n)", skills: [.detail, .purpose, .inference, .synonym])) }
        for n in 1...2 { sets.append(set7("d\(n)", passages: 2, skills: [.detail, .detail, .detail, .detail, .crossRef])) }
        for n in 1...2 { sets.append(set7("t\(n)", passages: 3, skills: [.detail, .detail, .detail, .crossRef, .crossRef])) }
        sets.append(set6("a1"))
        let bank = ReadingBank(sets: sets)

        let fresh = ReadingPicker.testSets(from: bank, plan: .part7Mini, lastSeen: [:])
        XCTAssertEqual(fresh.map(\.id), ["two1", "two2", "three1", "three2", "four1", "d1", "t1"])
        XCTAssertEqual(fresh.reduce(0) { $0 + $1.questions.count }, 24)

        // 이미 푼 세트는 뒤로 밀린다.
        let seen = ["two1": day0, "d1": day0, "four1": day0]
        let next = ReadingPicker.testSets(from: bank, plan: .part7Mini, lastSeen: seen)
        XCTAssertEqual(next.map(\.id), ["two2", "two3", "three1", "three2", "four2", "d2", "t1"])

        // 이미 푼 세트도 같은 문제 수를 우선하고, 그 크기가 부족할 때만 다른 크기로 채운다.
        let full = ReadingPicker.testSets(from: bank, plan: .part7Full, lastSeen: seen)
        XCTAssertEqual(full.filter { $0.layout == .single }.count, 8, "단일 지문은 있는 만큼만")
        XCTAssertEqual(full.filter { $0.layout == .double }.map(\.id), ["d2", "d1"])
        XCTAssertEqual(full.filter { $0.layout == .triple }.map(\.id), ["t1", "t2"])
        XCTAssertEqual(Set(full.map(\.id)).count, full.count, "같은 세트를 두 번 내지 않는다")
        XCTAssertEqual(full.map { $0.layout.rawValue }, full.map { $0.layout.rawValue }.sorted(), "단일 → 이중 → 삼중 순서")
        let singleCounts = full.filter { $0.layout == .single }.map(\.questions.count)
        XCTAssertEqual(singleCounts, singleCounts.sorted(), "단일 지문은 문제 수가 적은 것부터")

        XCTAssertEqual(ReadingPicker.testSets(from: bank, plan: .part6, lastSeen: [:]).map(\.id), ["a1"])
    }

    // MARK: 집계

    func testSummaryKeepsFirstAndLast() {
        var summary = ReadingQuestionSummary(first: ReadingAttemptInfo(
            questionId: "q", correct: false, seconds: 40, answeredAt: day0, evidence: .missed))
        summary.add(ReadingAttemptInfo(questionId: "q", correct: true, seconds: 20, answeredAt: day0.addingTimeInterval(100)))
        XCTAssertFalse(summary.firstCorrect)
        XCTAssertEqual(summary.firstEvidence, .missed)
        XCTAssertTrue(summary.lastCorrect)
        XCTAssertEqual(summary.attempts, 2)
        XCTAssertEqual(summary.wrongCount, 1)
        XCTAssertEqual(summary.lastWrongAt, day0)
        // 더 이른 답이 나중에 들어와도 처음 답으로 잡는다.
        summary.add(ReadingAttemptInfo(questionId: "q", correct: true, seconds: 10, answeredAt: day0.addingTimeInterval(-50), evidence: nil))
        XCTAssertTrue(summary.firstCorrect)
        XCTAssertNil(summary.firstEvidence)
        XCTAssertEqual(summary.firstSeconds, 10)
    }

    func testStatsByPartSkillKindLayout() {
        let multi = ReadingSet(id: "m1", part: .part7, passages: [passage(.advertisement), passage(.form)], questions: [
            question("m1-q1", .detail, evidence: [ReadingRef(p: 0, b: 0, u: 0)]),
            question("m1-q2", .crossRef, evidence: [ReadingRef(p: 1, b: 0, u: 1), ReadingRef(p: 0, b: 0, u: 0)]),
        ])
        let bank = ReadingBank(sets: [set7("s1", skills: [.detail, .inference]), multi, set6("a1")])
        func first(_ id: String, _ correct: Bool, _ seconds: Double, _ evidence: ReadingEvidenceResult? = nil) -> ReadingQuestionSummary {
            ReadingQuestionSummary(first: ReadingAttemptInfo(questionId: id, correct: correct, seconds: seconds, answeredAt: day0, evidence: evidence))
        }
        let summaries = [
            first("s1-q1", true, 50), first("s1-q2", false, 70, .found),
            first("m1-q1", true, 60), first("m1-q2", false, 80, .missed),
            first("a1-q1", true, 20), first("gone-q1", false, 10),
        ]
        let part7 = ReadingStats.compute(summaries: summaries, bank: bank, part: .part7)
        XCTAssertEqual(part7.firstTry.count, 4)
        XCTAssertEqual(part7.firstTry.correct, 2)
        XCTAssertEqual(part7.seenQuestions, 4)
        XCTAssertEqual(part7.seenSets, 2)
        XCTAssertEqual(part7.bySkill[.detail]?.count, 2)
        XCTAssertEqual(part7.bySkill[.crossRef]?.correct, 0)
        XCTAssertEqual(part7.byLayout[.single]?.count, 2)
        XCTAssertEqual(part7.byLayout[.double]?.count, 2)
        XCTAssertEqual(part7.byKind[.email]?.count, 2)
        XCTAssertEqual(part7.byKind[.advertisement]?.count, 1)
        XCTAssertEqual(part7.byKind[.form]?.count, 1, "연계 문제는 첫 근거가 있는 지문의 종류로 센다")
        XCTAssertEqual(part7.evidenceFound, 1)
        XCTAssertEqual(part7.evidenceMissed, 1)
        XCTAssertEqual(part7.firstTry.averageSeconds, 65)

        let part6 = ReadingStats.compute(summaries: summaries, bank: bank, part: .part6)
        XCTAssertEqual(part6.firstTry.count, 1)
        XCTAssertEqual(part6.bySkill[.vocab]?.correct, 1)
        XCTAssertEqual(part6.byKind[.notice]?.count, 1)
    }

    func testWeakSpots() {
        func tally(_ correct: Int, _ count: Int) -> Part5Tally {
            var tally = Part5Tally()
            for index in 0..<count { tally.add(correct: index < correct, seconds: 30) }
            return tally
        }
        let spots = ReadingAnalysis.weakSpots([
            .detail: tally(9, 10),       // 90% → 약점 아님
            .inference: tally(2, 6),     // (2+1)/(6+2) = 0.375
            .synonym: tally(0, 3),       // 3문제뿐 → 아직 순위에 넣지 않음
            .crossRef: tally(1, 4),      // (1+1)/(4+2) = 0.333
            .purpose: tally(3, 5),       // 0.571
            .notTrue: tally(5, 8),       // 0.6
        ])
        XCTAssertEqual(spots.map(\.skill), [.crossRef, .inference, .purpose])
        XCTAssertEqual(ReadingAnalysis.weakSpots([.detail: tally(10, 10)]).count, 0)
    }

    func testUnresolvedMisses() {
        func summary(_ id: String, lastCorrect: Bool, at offset: TimeInterval) -> ReadingQuestionSummary {
            ReadingQuestionSummary(questionId: id, firstAt: day0, firstCorrect: false, firstSeconds: 30, firstEvidence: nil,
                                   lastAt: day0.addingTimeInterval(offset), lastCorrect: lastCorrect, lastWrongAt: day0, attempts: 2, wrongCount: 1)
        }
        let ids = ReadingAnalysis.unresolvedMisses([
            summary("a", lastCorrect: false, at: 10), summary("b", lastCorrect: true, at: 20), summary("c", lastCorrect: false, at: 30),
        ])
        XCTAssertEqual(ids, ["c", "a"])
    }
}
