# Evidence archives

**Question.** The form of a capture that a research script reads, which a prune of `$MCSM_DATA/evidence` keeps or deletes as a whole.

**Answer.** Each such capture is one zip beside where its folder was, as `evidence/s2e1/oracle/dsp.zip` for the folder `evidence/s2e1/oracle/dsp`.
The entries keep the folder's paths. An entry is compressed with zstd (zip method 93), as the game folder's archives are, and stored when zstd saves less than a tenth.
Python 3.14 reads them with `zipfile`. Tests do not read them: a research script derives the values a test compares with into a fixture in the test's folder ([testing](../../../docs/areas/testing.md) "Test data").

**Files.**
- `evidence_zip.py`: packs a folder into its archive and checks every entry against its file, then deletes the folder; extracts an archive, or some of its entries, into a folder for a script that reads files.

**Run.**
```sh
python3.14 -I research/2026-12-02/evidence/evidence_zip.py pack "$MCSM_DATA/evidence/s2e1/oracle/dsp"
python3.14 -I research/2026-12-02/evidence/evidence_zip.py extract "$MCSM_DATA/evidence/s2e1/oracle/dsp.zip" /tmp/dsp
```
