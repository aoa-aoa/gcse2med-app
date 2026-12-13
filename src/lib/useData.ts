import { useFocusEffect } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";

/**
 * Load data for a screen, again whenever the screen comes back into view,
 * and on pull-to-refresh. Keeps the last good data if a reload fails.
 * `deps` are values that should trigger a fresh load when they change.
 */
export function useData<T>(load: () => Promise<T>, deps: unknown[] = []) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [refreshing, setRefreshing] = useState(false);
  const loadRef = useRef(load);
  useEffect(() => {
    loadRef.current = load;
  });
  const key = JSON.stringify(deps);

  const run = useCallback(async (manual = false) => {
    if (manual) setRefreshing(true);
    try {
      setData(await loadRef.current());
      setError(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Couldn't load. Pull down to try again.");
    } finally {
      if (manual) setRefreshing(false);
    }
  }, []);

  useFocusEffect(
    useCallback(() => {
      run();
      // `key` changes when the caller's deps change, which should reload.
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [run, key]),
  );

  return { data, error, refreshing, reload: () => run(true), setData };
}
