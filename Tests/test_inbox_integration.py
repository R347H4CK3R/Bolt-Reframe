from pathlib import Path
import re
import unittest

root=Path(__file__).parents[1]
inbox=(root/"Sources/BoltCrossDeviceInbox.swift").read_text()
client=(root/"Sources/BoltCrossDeviceClient.swift").read_text()

class IntegrationSourceContract(unittest.TestCase):
    def test_uses_shared_mode_and_never_auto_starts_on_appear(self):
        self.assertIn("@EnvironmentObject private var network: BoltNetwork",inbox)
        self.assertIn(".onChange(of: network.generation)",inbox)
        self.assertRegex(inbox,r"(?s)\.onChange\(of: network\.generation\).*?request\?\.cancel\(\)",)
        appearance=inbox.split(".onAppear",1)[1].split(".onDisappear",1)[0]
        self.assertNotRegex(appearance,r"\.send\(|\.poll\(|connect\(\)|run\(")

    def test_every_manual_request_has_mode_and_generation_checks(self):
        for name in ("connect()", "run(sending: Bool)"):
            start=inbox.index("private func "+name)
            block=inbox[start:].split("\n    private func",1)[0]
            self.assertIn("guard request == nil, network.mode == .auto",block)
            self.assertIn("let generation = network.generation",block)
            self.assertIn("try ensureNetwork(generation)",block)
        for line in re.findall(r"let page = try await client\.poll[^\n]*\n\s*([^\n]+)",inbox):
            self.assertEqual(line,"try ensureNetwork(generation)")
        self.assertNotIn("http://",client)
        self.assertIn('kSecAttrAccessibleWhenUnlockedThisDeviceOnly',inbox)

if __name__ == "__main__":
    unittest.main()
