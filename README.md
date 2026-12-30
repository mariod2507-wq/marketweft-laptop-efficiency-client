# Marketweft Laptop Efficiency Client

**0.1.0 release candidate — unsigned and not approved by a signing service.**

The standalone client is distributed under the MIT licence; see [LICENSE](LICENSE).

A standalone, local-only Windows companion for observing memory, CPU, page activity
and supported battery discharge telemetry, and testing a reversible browser
sleeping-tab recommendation. It does not require a network service, account, or
administrator rights.

## Before you run

- The source candidate requires native Windows PowerShell 5.1 syntax/runtime
  validation and a controlled trial before retention or distribution.
- Read the source. Wait for a verifiable, trusted Authenticode signature if your
  execution policy requires one. The launchers honor your existing policy;
  they do not set it, unblock files or change certificate trust.
- Save open work, keep the same workload and power source during measurements,
  and do not intentionally stress a low-memory device or drain its battery.

## Local operation

1. **Monitor Only.cmd**: collect real Windows aggregate data without changing settings.
2. **Start Local Trial.cmd**: type START to allow the temporary recommendation.
   The default sequence measures 3-minute baseline, 6-minute settling, and
   3-minute after windows. If the baseline is near the target, no intervention
   takes place. Existing relevant user/machine Edge policies are not overwritten.
3. **Keep Settings.cmd**: after reviewing useful results, explicitly type KEEP to
   retain the optional recommendation. It is not an automatic background service.
4. **Restore Marketweft.cmd**: remove the recommendation added by this program.
   Restoration checks the values and does not remove values changed externally.

## Exact configuration change

With explicit opt-in and only if both relevant policies are absent, it creates
two recommended per-user Edge DWORDs:
`HKCU\Software\Policies\Microsoft\Edge\Recommended`:
`SleepingTabsEnabled=1` and `SleepingTabsTimeout=300`.
These recommended values may be ignored by profile settings, particularly
personal Microsoft accounts. They do not prove that any tab slept.
The trial attempts restoration at exit. A recovery record permits manual
restoration after a crash. No system processes, browser tabs, drives, graphics
drivers, security settings, startup tasks, page files, cooling or CPU settings
are changed. Save background work before sleeping tabs.

## Outputs and limitations

Results remain in `%LOCALAPPDATA%\MarketweftEfficiencyClient\`:
`summary.txt`, `summary.json`, and `measurements.csv` per run.
Memory counters are real, as are available CPU and paging counters. Battery
power is reported only for a valid absolute-unit discharging battery; AC,
relative-unit or unavailable readings remain unknown. Measurements are not wall
power or CPU temperature. Performance and capability claims require replicated
observations at comparable completed work, latency and environmental conditions.
Lower utilisation alone is not proof of better performance.

## Privacy policy

This program performs all operations locally. It does not contact networked
systems, collect identities, browser URLs or secrets, nor transmit its reports,
telemetry or machine identifiers. Reports are local files; users decide whether
to share them. No closed-source component is needed to run the client.

## Uninstallation

Run Restore Marketweft.cmd to remove the program-created settings before deleting
the extracted program folder. If restoration reports a conflict, leave the
externally changed values alone and resolve it before deleting the recovery file.
The user can separately remove local historical reports at the path above once no
recovery record is needed. No installation service or scheduled task is created.

## Code signing policy — draft, not an existing agreement

The planned signing route is SignPath Foundation, subject to acceptance.
No signed release currently exists. Before onboarding, the maintainer must
publish only this repository, enable MFA,
identify author/reviewer/approver roles, approve each signing request, and
replace this draft policy with the actual accepted arrangement and maintainer
links. Do not claim sponsorship until approved. Do not include private signing
keys, system credentials, private client settings or unrelated repositories.

Microsoft documentation:
- [Sleeping tabs](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/SleepingTabsEnabled)
- [Timeout](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/sleepingtabstimeout)
- [Battery units](https://learn.microsoft.com/en-us/windows/win32/power/battery-information-str)
