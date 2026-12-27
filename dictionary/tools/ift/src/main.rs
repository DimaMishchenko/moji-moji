use riegeli::{ReaderOptions, RecordReader};
use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufReader, Error, ErrorKind};
use std::path::Path;
use std::slice::Iter;

fn integer(source: &mut Iter<'_, u8>) -> Result<u64, Error> {
    let mut value = 0u64;
    for offset in (0..64).step_by(7) {
        let next = *source.next().ok_or(Error::from(ErrorKind::UnexpectedEof))?;
        value |= u64::from(next & 127) << offset;
        if next < 128 {
            return Ok(value);
        }
    }
    Err(Error::from(ErrorKind::InvalidData))
}

fn codepoint_count(record: &[u8]) -> Result<(char, u64), Error> {
    let mut fields = record.iter();
    assert_eq!(integer(&mut fields)?, 10);
    let length = usize::try_from(integer(&mut fields)?).map_err(|_| ErrorKind::InvalidData)?;
    let start = fields.len();
    let code = u32::try_from(integer(&mut fields)?).map_err(|_| ErrorKind::InvalidData)?;
    while start - fields.len() < length {
        assert_eq!(integer(&mut fields)?, u64::from(code));
    }
    assert_eq!(start - fields.len(), length);
    assert_eq!(integer(&mut fields)?, 16);
    let count = integer(&mut fields)?;
    assert_eq!(fields.len(), 0);
    let character = char::from_u32(code).ok_or_else(|| Error::from(ErrorKind::InvalidData))?;
    Ok((character, count))
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let source = File::open(root.join(".cache/Script_emoji.riegeli"))?;
    let mut reader = RecordReader::new(BufReader::new(source), ReaderOptions::new())?;
    let mut counts = BTreeMap::new();
    let mut previous = u64::MAX;
    while let Some(record) = reader.read_record()? {
        let (point, count) = codepoint_count(&record)?;
        assert!(count <= previous && counts.insert(point, count).is_none());
        previous = count;
    }
    let catalog = std::fs::read_to_string(root.join("data/unicode/catalog.tsv"))?;
    for line in catalog.lines() {
        let mut fields = line.split('\t');
        let glyph = fields
            .next()
            .ok_or_else(|| Error::from(ErrorKind::InvalidData))?;
        if fields.next() != Some(glyph) {
            continue;
        }
        let mut scalars = glyph.chars().filter(|c| *c != '\u{fe0f}');
        let point = scalars
            .next()
            .ok_or_else(|| Error::from(ErrorKind::InvalidData))?;
        if scalars.next().is_none()
            && let Some(count) = counts.get(&point)
        {
            println!("{glyph}\t{count}");
        }
    }
    Ok(())
}
