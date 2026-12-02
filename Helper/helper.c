// Tacho-Helfer: läuft (nach Installation) mit Root-Rechten und gibt für
// jeden Prozess eine Zeile aus:
//   pid energie_in_nanojoule zuständige_pid cpu_zeit_in_mach_ticks speicher_in_byte
// Speicher ist der „physical footprint“, den auch die Aktivitätsanzeige zeigt.
// Bewusst minimal: keine Argumente, keine Umgebungsvariablen, keine Dateien.
#include <dlfcn.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>

int main(void) {
    pid_t (*responsible)(pid_t) =
        (pid_t (*)(pid_t))dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");

    int count = proc_listallpids(NULL, 0);
    if (count <= 0) return 1;
    count += 64;
    pid_t *pids = calloc((size_t)count, sizeof(pid_t));
    if (!pids) return 1;
    count = proc_listallpids(pids, count * (int)sizeof(pid_t));

    for (int i = 0; i < count; i++) {
        struct rusage_info_v6 info;
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V6, (rusage_info_t *)&info) != 0) continue;
        pid_t owner = responsible ? responsible(pids[i]) : pids[i];
        if (owner <= 0) owner = pids[i];
        printf("%d %llu %d %llu %llu\n", pids[i], (unsigned long long)info.ri_energy_nj, owner,
               (unsigned long long)(info.ri_user_time + info.ri_system_time),
               (unsigned long long)info.ri_phys_footprint);
    }
    return 0;
}
