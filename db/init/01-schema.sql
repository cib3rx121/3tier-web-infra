CREATE TABLE notes (
    id   SERIAL PRIMARY KEY,
    text VARCHAR(100) NOT NULL
);

INSERT INTO notes (text) VALUES
    ('First note, created by the init script'),
    ('Second note');
