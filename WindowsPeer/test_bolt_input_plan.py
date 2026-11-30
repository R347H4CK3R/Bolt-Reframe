import unittest
from bolt_input_plan import StopPlan, validate, perform

class TestBoundedInput(unittest.TestCase):
    def test_three_actions_stop_at_focus_change(self):
        plan = validate([{"kind":"click","x":3,"y":2},{"kind":"type","text":"draft"},
                         {"kind":"key","key":"TAB"}], (80,25))
        focus = iter(["editor","editor","different-window"])
        executed = []
        with self.assertRaises(StopPlan):
            perform(plan, "editor", lambda: next(focus), lambda: True, executed.append)
        self.assertEqual([x.kind for x in executed], ["click","type"])

    def test_denies_shell_hotkey_control_text_and_unbounded_click(self):
        for row in [{"kind":"key","key":"WIN+R"},{"kind":"type","text":"hello\nbad"},
                    {"kind":"click","x":80,"y":1},{"kind":"wheel","delta":500}]:
            with self.assertRaises(ValueError):
                validate([row], (80,25))

    def test_cancel_prevents_first_input(self):
        actions = validate([{"kind":"type","text":"draft"}], (100,100))
        found = []
        with self.assertRaises(StopPlan):
            perform(actions, "editor", lambda: "editor", lambda: False, found.append)
        self.assertEqual(found, [])
