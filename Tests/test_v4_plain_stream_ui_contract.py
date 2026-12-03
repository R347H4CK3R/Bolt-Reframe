import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = (ROOT / "Sources/OneKitApp.swift").read_text()


class PlainStreamConsumer(unittest.TestCase):
    def test_explicit_route_bounded_and_offline(self):
        self.assertIn('Button("Send this message as offline plain chat"', APP)
        self.assertEqual(APP.count('state.sendOfflinePlainText(through: network)'), 1)
        self.assertIn('state.send(through:network,memories:', APP)
        method = APP.split('func sendOfflinePlainText(through network: BoltNetwork)', 1)[1].split('func cancelPlainTextTurn()', 1)[0]
        for item in ('!temporarySession', 'network.mode == .offline', 'network.generation == generation',
                     '.bufferingNewest(1)', 'answerRegularTextOnly(question', 'try Task.checkCancellation()',
                     'plainDraftGate.retire(turn)', 'entries.append(Bubble(mine:false,text:reply.text'):
            self.assertIn(item, method)
        for item in ('ToolCore', '.relevant(', 'recent =', 'voiceFinished', 'Storage.workspace'):
            self.assertNotIn(item, method)

    def test_drafts_not_archived_or_in_temporary_and_closed_on_exit(self):
        self.assertIn('Text(partial)', APP)
        self.assertNotIn('Bubble(mine:false,text:partial', APP)
        temporary = APP.split('private struct BoltTemporaryChatScreen: View', 1)[1]
        self.assertNotIn('plainTextDraft', temporary)
        self.assertNotIn('sendOfflinePlainText', temporary)
        cancel = APP.split('func cancel() {', 1)[1].split('func memoryWarning()', 1)[0]
        self.assertLess(cancel.index('clearPlainDraft(turn)'), cancel.index('task.cancel()'))
        view = APP.split('struct ChatScreen: View {', 1)[1]
        disappear = view.split('.onDisappear {', 1)[1].split('        }', 1)[0]
        self.assertIn('cancelPlainTextTurn()', disappear)
        self.assertIn('confirmOfflinePlainText = false', disappear)
        self.assertIn('.onChange(of:network.generation) { _,_ in state.cancelPlainTextTurn() }', APP)
        self.assertIn('if scene == .background { voice.stop(); state.cancelVoiceTurn(); state.cancelPlainTextTurn() }', APP)


if __name__ == '__main__':
    unittest.main()
