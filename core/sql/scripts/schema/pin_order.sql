CREATE INDEX IF NOT EXISTS clips_pin_order ON clips(pinned DESC, id DESC);
