//
//  SpeechService.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 26/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import AVFoundation
import SwiftUI


class SpeechSynthesizerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onSpeechFinished: ((AVSpeechUtterance) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onSpeechFinished?(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onSpeechFinished?(utterance)
    }
}

@MainActor final class SpeechSynthesizer: NSObject, ObservableObject {
    static let shared = SpeechSynthesizer()
    private let synthesizer = AVSpeechSynthesizer()
    private let delegate = SpeechSynthesizerDelegate()
    private let reader = ServerSpeechReader()
    private var request = 0
    private var onFinished: (() -> Void)?
    private var utterance: AVSpeechUtterance?
    private var interruption: NSObjectProtocol?

    @Published var isSpeaking = false
    @Published var voices: [AVSpeechSynthesisVoice] = []
    @Published var failure: String?

    override init() {
        super.init()
        synthesizer.delegate = delegate
        delegate.onSpeechFinished = { @Sendable [weak self] utterance in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.utterance === utterance else { return }
                    self.complete()
                }
            }
        }
#if os(iOS)
        interruption = SpeechInterruption.observe { [weak self] in
            guard let self, self.utterance != nil else { return }
            self.halt()
        }
#endif
        fetchVoices()
    }

    func getVoiceIdentifier(for text: String) -> String? {
        let language = text.range(of: "\\p{Cyrillic}", options: .regularExpression) != nil ? "ru" : "en"
        let stored = UserDefaults.standard.string(forKey: "voiceIdentifier")
        if let voice = voices.first(where: { $0.identifier == stored }), voice.language.hasPrefix(language) {
            return voice.identifier
        }
        if let voice = voices.first(where: { $0.language.hasPrefix(language) }) {
            return voice.identifier
        }
        if let voice = voices.first(where: { $0.identifier == stored }) {
            return voice.identifier
        }
        return voices.first?.identifier
    }
    
    func speak(text: String, onFinished: @escaping () -> Void = {}) async {
        halt()
        failure = nil
        let current = request
        self.onFinished = onFinished
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else {
            complete()
            return
        }
        if let client = AccountStore.shared.client, await Self.serverSpeaks(client) {
            guard current == request else { return }
            read(text, client: client)
            return
        }
        guard current == request else { return }
        if !speakOnDevice(text: text) {
            fail(String(localized: "This device has no voice to read with."))
        }
    }

    private static func serverSpeaks(_ client: HubClient) async -> Bool {
        await SpeechCapabilities.shared.refresh(client)
        return SpeechCapabilities.shared.flag("hub_speech") == true && SpeechVoices.shared.available != false
    }

    private func read(_ text: String, client: HubClient) {
        let current = request
        withAnimation {
            isSpeaking = true
        }
        reader.read(text, client: client, voice: SpeechVoices.shared.voice) { [weak self] result in
            guard let self, current == self.request else { return }
            switch result {
            case .finished:
                self.complete()
            case .failed(let started):
                if !started, self.speakOnDevice(text: text) {
                    return
                }
                self.fail(String(localized: "Lost connection to the server."))
            }
        }
    }

    private func speakOnDevice(text: String) -> Bool {
        guard let identifier = getVoiceIdentifier(for: text), let voice = AVSpeechSynthesisVoice(identifier: identifier) else {
            return false
        }
        SpeechPlaybackSession.begin()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.5
        self.utterance = utterance
        withAnimation {
            isSpeaking = true
        }
        synthesizer.speak(utterance)
        return true
    }

    private func complete() {
        let finished = onFinished
        onFinished = nil
        utterance = nil
        if isSpeaking {
            withAnimation {
                isSpeaking = false
            }
        }
        SpeechPlaybackSession.end()
        finished?()
    }

    private func fail(_ message: String) {
        failure = message
        complete()
    }

    private func halt() {
        request += 1
        reader.stop()
        utterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        complete()
    }

    func stopSpeaking() async {
        halt()
    }


    func fetchVoices() {
        let voices = AVSpeechSynthesisVoice.speechVoices().sorted { (firstVoice: AVSpeechSynthesisVoice, secondVoice: AVSpeechSynthesisVoice) -> Bool in
            return firstVoice.quality.rawValue > secondVoice.quality.rawValue
        }
        
        /// prevent state refresh if there are no new elements
        let diff = self.voices.elementsEqual(voices, by: { $0.identifier == $1.identifier })
        if diff {
            return
        }
        
        DispatchQueue.main.async {
            self.voices = voices
        }
    }
}
