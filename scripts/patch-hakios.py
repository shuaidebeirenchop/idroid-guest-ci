#!/usr/bin/env python3
import re

p = 'deps/hakios/userland/redwood_anisetted.mm'
s = open(p).read()
pat = re.compile(
    r'auto ps = std::make_unique<apple_auth::ProvisioningSession>\(\s*'
    r'apple_auth::ByteView\(spim_bytes\.data\(\), spim_bytes\.size\(\)\),\s*'
    r'hw, \(uint32_t\)now, eff_dsid\);'
)
new = '''auto ps = is_store_amd
\t\t\t    ? std::make_unique<apple_auth::ProvisioningSession>(
\t\t\t          apple_auth::ByteView(spim_bytes.data(), spim_bytes.size()),
\t\t\t          hw, (uint32_t)now, apple_auth::ProfileKind::store)
\t\t\t    : std::make_unique<apple_auth::ProvisioningSession>(
\t\t\t          apple_auth::ByteView(spim_bytes.data(), spim_bytes.size()),
\t\t\t          hw, (uint32_t)now, apple_auth::ProfilePlatform::mac);'''
s2, n = pat.subn(new, s, count=1)
print('patched ProvisioningSession call count =', n)
if n != 1:
    raise SystemExit('target ProvisioningSession call not found')
open(p, 'w').write(s2)
