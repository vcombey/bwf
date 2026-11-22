CREATE TABLE public.notes (
    heading text PRIMARY KEY,
    body text,
    published boolean NOT NULL DEFAULT false
);

INSERT INTO public.notes (heading, body, published)
VALUES ('BWF', '<bonjour & salut>', true);
