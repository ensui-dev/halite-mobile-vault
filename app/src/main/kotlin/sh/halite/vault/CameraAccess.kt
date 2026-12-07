package sh.halite.vault

/** Whether the scanner may use the camera: asking now, refused but askable again, or refused for good. */
enum class CameraAccess {
    GRANTED,
    ASKING,
    CAN_ASK,
    BLOCKED,
    ;

    companion object {
        /**
         * Where the scanner goes after the system's camera request came back refused. Android
         * gives no rationale both before any refusal and once it won't ask again, and a dialog
         * dismissed with Back isn't a refusal. So: a rationale means the system can still ask; no
         * rationale after a refusal, or straight after [Allow camera] was tapped, means it won't
         * (the request came back without a dialog); otherwise the dialog was dismissed and
         * [Allow camera] still works.
         */
        fun afterRefusal(rationale: Boolean, refusedBefore: Boolean, askedByButton: Boolean): CameraAccess = when {
            rationale -> CAN_ASK
            refusedBefore || askedByButton -> BLOCKED
            else -> CAN_ASK
        }
    }
}
