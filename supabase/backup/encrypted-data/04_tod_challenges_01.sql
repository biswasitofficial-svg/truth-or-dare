-- Encrypted production snapshot: tod_challenges, chunk 1; 3 rows.
-- PGP AES-256 ciphertext; restore with psql variable backup_key.
INSERT INTO public.tod_challenges OVERRIDING SYSTEM VALUE
SELECT * FROM jsonb_populate_recordset(NULL::public.tod_challenges, extensions.pgp_sym_decrypt(decode('ww0ECQMCmy3Zmt1kE6130sBxAXjxnfsE5hwkxbJGyXl2UdDaFDqISY9tBULJ837LeNbHmUqBjLY0
HwkAP8iN3RYvaPLsYydiN8hIYtxXw7XhMhl7XCJVOo1/gVdO1mWF8UgtoohhyTvYNBJdNwSnlDER
7CcFgx8vwV9DrxXvwXwXEh2Wm57bky2lkjt4xymunEg6Abf2jiU1uCRsViyHRpOBvwgxlBGEOw0k
bI9D3MWQUtkukcImhV0W81LcUd1g1/2PKXHZukdkH+pFH//RrTC4A/IM7VDWwqxgTV/89eFSxbCM
6CaBP3dqPmMHW99Lz2vzmE1n5soASB2I6wCdykLhdR0TlUJBDzS32BwE+QPRfTJb08RZ3BL98qkv
3xrnrQkPebVbcAIzi+Q1G0SHrMwLjEglRfEnCdc56Y+4w9VvEk4=','base64'), :'backup_key')::jsonb);
