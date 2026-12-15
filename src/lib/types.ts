export interface DependencyStatus {
  scrcpy_found: boolean;
  scrcpy_version: string | null;
  adb_found: boolean;
  adb_version: string | null;
  os: string;
}
