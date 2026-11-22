SELECT heading, body FROM public.notes WHERE published = $1 ORDER BY heading LIMIT 1
