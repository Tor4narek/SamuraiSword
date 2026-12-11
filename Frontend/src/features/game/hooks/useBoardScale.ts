import { useEffect, useState, type RefObject } from 'react';

export function useBoardScale(viewport: RefObject<HTMLDivElement | null>) {
  const [scale, setScale] = useState(1);

  useEffect(() => {
    const element = viewport.current;
    if (!element) return;
    const updateScale = () => setScale(Math.min(1, element.clientHeight / 960));
    const observer = new ResizeObserver(updateScale);
    observer.observe(element);
    updateScale();
    return () => observer.disconnect();
  }, [viewport]);

  return scale;
}
