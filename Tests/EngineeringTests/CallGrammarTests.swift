import Engineering
import TestKit

// What's typed in ⌘L's list for the thing a connection goes on to: whose it is and what of it is called (`CallGrammar`).

/// `owner | member`, a member as its own grammar prints it.
private func said(_ typed: String) -> String {
    guard let call = CallGrammar.read(typed) else { return "nothing" }
    let member = switch call.member {
    case .method(let method)?: MethodGrammar.print(method)
    case .endpoint(let endpoint)?: EndpointGrammar.print(endpoint)
    case nil: "-"
    }
    return "\(call.isOwn ? "own" : call.owner.isEmpty ? "-" : call.owner) | \(member)"
}

@MainActor let callGrammarTests = Suite("What a call names", [
    test("a class and its method, as each language writes them; a name alone; a call alone") {
        for (typed, means) in [
            ("RefundsService.create", "RefundsService | create"),
            ("RefundsService.create(order, amount: Int) -> Refund", "RefundsService | create(order, amount: Int) → Refund"),
            ("RefundsService#create", "RefundsService | create"),
            ("Refunds::Create.call", "Refunds::Create | call"),
            ("Refund::create", "Refund | create"),
            ("App\\Services\\Refunds::create()", "App\\Services\\Refunds | create()"),
            ("com.shop.RefundsService.create", "com.shop.RefundsService | create"),
            ("std::vector::push_back", "std::vector | push_back"),
            ("Refunds::_build", "Refunds | _build"),
            ("RefundsService", "RefundsService | -"),
            ("Refunds::Create", "Refunds::Create | -"),
            ("refunds", "refunds | -"),
            ("Payments Gateway", "Payments Gateway | -"),
            ("Payments Gateway.refund", "Payments Gateway | refund"),
            ("validate(order)", "- | validate(order)"),
            ("total -> Money", "- | total → Money"),
            ("RefundsService.", "RefundsService | -"),
            ("RefundsService:", "RefundsService: | -"),
            ("RefundsService::", "RefundsService:: | -"),
            ("  RefundsService.create  ", "RefundsService | create"),
        ] { expectEqual(said(typed), means, typed) }
    },
    test("the caller's own, as each language says it, and what it holds by the name it holds it by") {
        for (typed, means) in [
            ("self.validate(order)", "own | validate(order)"),
            ("this.validate()", "own | validate()"),
            ("$this->validate(order)", "own | validate(order)"),
            ("self::validate", "own | validate"),
            ("cls.build", "own | build"),
            ("this.gateway.refund(charge)", "gateway | refund(charge)"),
            ("$this->gateway->refund(charge)", "gateway | refund(charge)"),
            ("selfie.take", "selfie | take"),
            ("self", "self | -"),
        ] { expectEqual(said(typed), means, typed) }
    },
    test("PHP's and C++'s arrow between two names is a dot; with a space round it, or before a type's capital, it says what's given back") {
        for (typed, means) in [
            ("RefundsService->create(order)", "RefundsService | create(order)"),
            ("refunds->create", "refunds | create"),
            ("service->Create(order)", "service | Create(order)"),
            ("RefundsService->create(order)->Refund", "RefundsService | create(order) → Refund"),
            ("create->Refund", "- | create → Refund"),
            ("create -> refund", "- | create → refund"),
            ("create(user->id)", "- | create(user->id)"),
        ] { expectEqual(said(typed), means, typed) }
    },
    test("a dot inside brackets, between digits or first of all parts nothing") {
        for (typed, means) in [
            ("Orders.find(params.id)", "Orders | find(params.id)"),
            ("Mailer.send(to: user.email) -> Mail.Receipt", "Mailer | send(to: user.email) → Mail.Receipt"),
            ("Stripe 2.1", "Stripe 2.1 | -"),
            (".env", ".env | -"),
            ("...", "... | -"),
            ("Orders...", "Orders... | -"),
            (":create", ":create | -"),
        ] { expectEqual(said(typed), means, typed) }
        expectEqual(said(""), "nothing")
        expectEqual(said("  \n "), "nothing")
    },
    test("an HTTP method before a path is an endpoint, in any case, with the API's name before it or none") {
        for (typed, means) in [
            ("POST /v1/refunds", "- | POST /v1/refunds"),
            ("post /v1/refunds (NewRefund) -> 201 Refund", "- | POST /v1/refunds (NewRefund) → 201 Refund"),
            ("Stripe API.POST /v1/refunds", "Stripe API | POST /v1/refunds"),
            ("Stripe API POST /v1/refunds/{id}", "Stripe API | POST /v1/refunds/{id}"),
            ("/v1/refunds", "/v1/refunds | -"),
            ("Post office", "Post office | -"),
            ("Mailbox.get", "Mailbox | get"),
        ] { expectEqual(said(typed), means, typed) }
    },
])
