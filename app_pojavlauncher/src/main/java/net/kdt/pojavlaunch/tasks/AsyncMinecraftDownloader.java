package net.kdt.pojavlaunch.tasks;

import net.kdt.pojavlaunch.JMinecraftVersionList;
import net.kdt.pojavlaunch.extra.ExtraConstants;
import net.kdt.pojavlaunch.extra.ExtraCore;
import net.kdt.pojavlaunch.value.launcherprofiles.MinecraftProfile;

public class AsyncMinecraftDownloader {
    public static String normalizeVersionId(String versionString) {
        JMinecraftVersionList versionList = (JMinecraftVersionList) ExtraCore.getValue(ExtraConstants.RELEASE_TABLE);
        if(versionList == null || versionList.versions == null || versionString == null) return versionString;
        if (MinecraftProfile.LATEST_RELEASE.equals(versionString) || MinecraftProfile.LATEST_SNAPSHOT.equals(versionString)) {
            if (versionList.latest == null) return versionString;
            String channel = MinecraftProfile.LATEST_RELEASE.equals(versionString) ? "release" : "snapshot";
            String resolvedVersion = versionList.latest.get(channel);
            return resolvedVersion == null || resolvedVersion.isEmpty() ? versionString : resolvedVersion;
        }
        return versionString;
    }

    public static JMinecraftVersionList.Version getListedVersion(String normalizedVersionString) {
        JMinecraftVersionList versionList = (JMinecraftVersionList) ExtraCore.getValue(ExtraConstants.RELEASE_TABLE);
        if(versionList == null || versionList.versions == null) return null; // can't have listed versions if there's no list
        if (normalizedVersionString == null) return null;
        for(JMinecraftVersionList.Version version : versionList.versions) {
            if(version != null && normalizedVersionString.equals(version.id)) return version;
        }
        return null;
    }

    public interface DoneListener{
        void onDownloadDone();
        void onDownloadFailed(Throwable throwable);
    }
}
