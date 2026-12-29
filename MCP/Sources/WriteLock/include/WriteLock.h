#ifndef WRITE_LOCK_H
#define WRITE_LOCK_H

/// Verbietet dem laufenden Prozess dauerhaft jedes Schreiben, Löschen und
/// Verschieben von Dateien, dazu Netzwerk und Start anderer Programme. Ergebnis 0 bei Erfolg.
int enable_write_lock(void);

#endif
