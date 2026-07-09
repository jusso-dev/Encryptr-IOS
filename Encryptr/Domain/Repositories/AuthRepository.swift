import Foundation

protocol AuthRepository: Sendable {
    func currentAccount() async -> UserAccount?
    func signUp(email: String, password: String) async throws -> UserAccount
    func signIn(email: String, password: String) async throws -> UserAccount
    func signInAnonymously() async throws -> UserAccount
    func signOut() async throws
    func deleteAccount() async throws
}
