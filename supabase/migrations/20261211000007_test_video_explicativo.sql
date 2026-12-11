-- Atributo opcional «Vídeo explicativo» de la entidad Test: enlace https
-- (YouTube, Google Drive…) a un vídeo que muestra cómo se realiza el test.
-- No se almacenan archivos. Las políticas RLS de public.test y la auditoría
-- (to_jsonb de la fila) cubren la columna sin cambios.
alter table public.test add column video_url text
  constraint test_video_url_https check (video_url is null or (video_url ~ '^https://[^[:space:]]+$' and length(video_url) <= 500));
comment on column public.test.video_url is 'Enlace opcional (https) a un vídeo explicativo de la realización del test';
