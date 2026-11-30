@IsTest
private class AccountServiceTest {
    @IsTest
    static void labelWorks() { AccountService.label(new Account()); }
    @IsTest(isParallel=true)
    private static void second() { }
}
