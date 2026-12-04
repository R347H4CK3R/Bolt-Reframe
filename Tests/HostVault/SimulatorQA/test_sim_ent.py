from sim_ent import *
import unittest

def host(xml, *, offset=None, duplicate=False):
    groups = 2 if duplicate else 1
    n = SEGMENT.size + groups*SECTION.size
    payload = MACH_HEADER.size+n
    address = 0x100000000
    total = payload + len(xml)
    off = payload if offset is None else offset
    return (MACH_HEADER.pack(0xfeedfacf,0x100000c,0,2,1,n,0,0)
        + SEGMENT.pack(0x19,n,TEXT_SEG,address,total,0,total,7,5,groups,0)
        + SECTION.pack(SECTION_NAME,TEXT_SEG,address+off,len(xml),off,0,0,0,0,0,0,0)*groups
        + xml)

class Fixture(unittest.TestCase):
    def test_match(self):
        xml = plistlib.dumps(EXPECTED)
        self.assertEqual(inspect_host(host(xml)),xml)
    def test_bad_identity_or_extra(self):
        for change in ({"application-identifier": "production"},
                       {"keychain-access-groups": [GROUP, "other"]},
                       {"com.apple.security.application-groups": ["other"]}):
            with self.assertRaises(ValueError):
                inspect_host(host(plistlib.dumps(EXPECTED | change)))
    def test_duplicate_key(self):
        xml=plistlib.dumps(EXPECTED).replace(
            b'</dict>',b'<key>application-identifier</key><string>'+GROUP.encode()+b'</string></dict>')
        with self.assertRaises(ValueError):
            inspect_host(host(xml))
    def test_duplicate_or_bad_sections(self):
        xml=plistlib.dumps(EXPECTED)
        for fixture in (host(xml, duplicate=True),host(xml, offset=1),host(xml)[:-1], b'short'):
            with self.assertRaises(ValueError):
                inspect_host(fixture)
    def test_hosted_test_cannot_carry_simulated_keys(self):
        fixture=bytearray(host(plistlib.dumps(EXPECTED)))
        struct.pack_into("<I",fixture,12,8)
        with self.assertRaisesRegex(ValueError, "hosted test has unexpected"):
            inspect(fixture, hosted_test=True)

    def test_wrong_cpu(self):
        fixture=bytearray(host(plistlib.dumps(EXPECTED)))
        struct.pack_into('<I',fixture,4,0x1000007)
        with self.assertRaises(ValueError):
            inspect_host(fixture)

if __name__ == "__main__":
    unittest.main()
