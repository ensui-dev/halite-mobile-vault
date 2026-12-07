# The core's rules come with its AAR (consumer rules).

# WorkManager (the backup reminder) brings Room 2.6.1, whose consumer rule keeps RoomDatabase
# subclasses but not their constructors. In R8's full mode (AGP's default) that drops the
# no-argument constructor Room calls by reflection, and the release build crashed at launch
# (NoSuchMethodException: WorkDatabase_Impl.<init>). Room 2.7's own rules keep it; until then:
-keep class * extends androidx.room.RoomDatabase { <init>(); }
