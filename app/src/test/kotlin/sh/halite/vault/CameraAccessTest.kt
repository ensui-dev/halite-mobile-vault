package sh.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Test

class CameraAccessTest {
    @Test fun aDialogDismissedWithBackStillOffersAllowCamera() {
        // The first ask, dismissed: no rationale, nothing refused yet.
        assertEquals(CameraAccess.CAN_ASK, CameraAccess.afterRefusal(rationale = false, refusedBefore = false, askedByButton = false))
    }

    @Test fun aFirstRefusalOffersAllowCamera() {
        assertEquals(CameraAccess.CAN_ASK, CameraAccess.afterRefusal(rationale = true, refusedBefore = false, askedByButton = false))
        assertEquals(CameraAccess.CAN_ASK, CameraAccess.afterRefusal(rationale = true, refusedBefore = true, askedByButton = true))
    }

    @Test fun noRationaleAfterARefusalMeansOpenSettings() {
        // The second refusal, or the screen opened again once the system stopped asking.
        assertEquals(CameraAccess.BLOCKED, CameraAccess.afterRefusal(rationale = false, refusedBefore = true, askedByButton = false))
        assertEquals(CameraAccess.BLOCKED, CameraAccess.afterRefusal(rationale = false, refusedBefore = true, askedByButton = true))
    }

    @Test fun allowCameraThatComesBackWithoutARationaleMeansOpenSettings() {
        // No loop of [Allow camera] that never shows a dialog.
        assertEquals(CameraAccess.BLOCKED, CameraAccess.afterRefusal(rationale = false, refusedBefore = false, askedByButton = true))
    }
}
